import AVFAudio
import Combine
import Foundation

/// All category changes, interruption decisions and input preferences live on the main actor.
@MainActor
final class AudioSessionManager {
    enum Event {
        case routeChanged(headphonesRemoved: Bool)
        case engineChanged(AVAudioEngine)
        case interrupted
        case ended(shouldResume: Bool)
        case reset
    }

    var onEvent: ((Event) -> Void)?
    private let session = AVAudioSession.sharedInstance()
    private var observers = Set<AnyCancellable>()
    private enum Use { case playback, monitoring }
    private var activeUse: Use?

    init() {
        observe(AVAudioSession.routeChangeNotification) { [weak self] note in
            let value = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            let previous = note.userInfo?[AVAudioSessionRouteChangePreviousRouteKey]
                as? AVAudioSessionRouteDescription
            let disconnected = value == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
                && previous?.outputs.contains(where: {
                    [AVAudioSession.Port.headphones, .bluetoothHFP, .bluetoothA2DP, .bluetoothLE, .usbAudio].contains($0.portType)
                }) == true
            self?.onEvent?(.routeChanged(headphonesRemoved: disconnected))
        }
        observe(.AVAudioEngineConfigurationChange) { [weak self] note in
            if let engine = note.object as? AVAudioEngine {
                self?.onEvent?(.engineChanged(engine))
            }
        }
        observe(AVAudioSession.mediaServicesWereResetNotification) { [weak self] _ in
            self?.activeUse = nil
            self?.onEvent?(.reset)
        }
        observeInterruptions()
    }

    var routeName: String {
        let route = session.currentRoute
        let output = route.outputs.first?.portName
        if activeUse == .monitoring, let input = route.inputs.first?.portName {
            if let output, output != input { return "\(input) → \(output)" }
            return input
        }
        return output ?? AppStrings.systemAudio
    }

    var outputLatency: TimeInterval { session.outputLatency + session.ioBufferDuration }

    func requestMicrophone() async -> Bool {
        if #available(iOS 17.0, *) {
            return await AVAudioApplication.requestRecordPermission()
        }
        return await withCheckedContinuation { continuation in
            session.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    // Keep ordinary playback available with no microphone permission and full stereo output.
    func activate(monitoring: Bool) throws {
        let use: Use = monitoring ? .monitoring : .playback
        guard use != activeUse else { return }
        activeUse = nil
        if monitoring {
            // Xcode 26 renamed the existing HFP option, with the same raw value on older iOS.
            #if compiler(>=6.2)
            let bluetooth: AVAudioSession.CategoryOptions = .allowBluetoothHFP
            #else
            let bluetooth: AVAudioSession.CategoryOptions = .allowBluetooth
            #endif
            try session.setCategory(.playAndRecord, mode: .measurement, options: bluetooth)
        } else {
            try session.setCategory(.playback, mode: .default)
        }
        try session.setActive(true)
        activeUse = use
        if monitoring { selectInput() }
    }

    func selectInput() {
        guard activeUse == .monitoring else { return }
        let route = session.currentRoute
        let available = session.availableInputs ?? []
        let wired = available.first { [AVAudioSession.Port.headsetMic, .usbAudio].contains($0.portType) }
        let handsFree = available.first { $0.portType == .bluetoothHFP }
        let wiredOutput = route.outputs.contains { [AVAudioSession.Port.headphones, .usbAudio].contains($0.portType) }
        // A wired output without a mic should use the phone's microphone.
        let preferred = wired ?? (wiredOutput ? nil : handsFree)
        if session.preferredInput?.uid != preferred?.uid {
            do { try session.setPreferredInput(preferred) }
            catch {
                // The accessory may have vanished after availableInputs was read.
                try? session.setPreferredInput(nil)
            }
        }
        // Override only the receiver. A permanent speaker override can steal headset routes.
        if session.preferredInput == nil, session.currentRoute.outputs.first?.portType == .builtInReceiver {
            try? session.overrideOutputAudioPort(.speaker)
        }
    }

    func deactivate() {
        guard activeUse != nil else { return }
        activeUse = nil
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func observe(_ name: Notification.Name, action: @escaping (Notification) -> Void) {
        NotificationCenter.default.publisher(for: name)
            .receive(on: DispatchQueue.main)
            .sink(receiveValue: action)
            .store(in: &observers)
    }

    private func interruptionBegan() {
        activeUse = nil
        onEvent?(.interrupted)
    }

    private func observeInterruptions() {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            observe(AVAudioSession.didBecomeInactiveNotification) { [weak self] note in
                guard let context = note.userInfo?[AVAudioSession.deactivationContextKey]
                        as? AVAudioSession.DeactivationContext, context.source == .system else { return }
                self?.interruptionBegan()
            }
            observe(AVAudioSession.resumptionRecommendationNotification) { [weak self] note in
                let context = note.userInfo?[AVAudioSession.resumptionContextKey]
                    as? AVAudioSession.ResumptionContext
                self?.onEvent?(.ended(shouldResume: context?.recommendation == .shouldResume))
            }
            return
        }
        #endif
        observe(AVAudioSession.interruptionNotification) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            switch type {
            case .began:
                self?.interruptionBegan()
            case .ended:
                let rawOptions = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
                self?.onEvent?(.ended(shouldResume: options.contains(.shouldResume)))
            @unknown default:
                break
            }
        }
    }
}
