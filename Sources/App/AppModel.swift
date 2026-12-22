import AVFAudio
import Combine
import Foundation

@MainActor
final class AppModel: ObservableObject {
    let player = AudioPlayerService()
    private let session = AudioSessionManager()
    private let detector = SignalDetectorService()
    private let tone = ConfirmationTone()

    @Published var settings: DetectorSettings {
        didSet {
            detector.settings = settings.sanitized
            if let data = try? JSONEncoder().encode(detector.settings) {
                UserDefaults.standard.set(data, forKey: Self.settingsKey)
            }
        }
    }

    @Published private(set) var monitoringEnabled = false
    @Published private(set) var isListening = false
    @Published private(set) var routeName = AppStrings.systemAudio
    @Published private(set) var statusText = AppStrings.micOff
    @Published private(set) var levelDB = -100.0
    @Published private(set) var peakHz = 0.0
    @Published private(set) var pulseCount = 0
    @Published private(set) var calibration: CalibrationPhase = .idle
    @Published var errorMessage: String?

    private static let settingsKey = "pulse.detector.v1"
    private static let monitoringKey = "pulse.monitoring"
    private var restored = false
    private var permissionGranted = false
    private var permissionTask: Task<Void, Never>?
    private var routeTask: Task<Void, Never>?
    private var restartTimes = [TimeInterval]()
    private var interruption = InterruptionState()
    private var calibrationOpen = false
    private var needsCalibrationStart = false
    private var wantsInput: Bool { monitoringEnabled || calibrationOpen }

    init() {
        let data = UserDefaults.standard.data(forKey: Self.settingsKey)
        let saved = data.flatMap { try? JSONDecoder().decode(DetectorSettings.self, from: $0) }
        settings = saved?.sanitized ?? DetectorSettings()
        detector.settings = settings
        routeName = session.routeName
        session.onEvent = { [weak self] event in self?.handle(event) }
        player.preparePlayback = { [weak self] in
            guard let self else { return }
            try session.activate(monitoring: isListening)
            routeName = session.routeName
        }
        player.onError = { [weak self] message in
            self?.releaseIfIdle()
            self?.reportError(message)
        }
        player.onPlayingChanged = { [weak self] playing in
            guard let self else { return }
            detector.isPlaying = playing
            if playing && calibrationOpen {
                needsCalibrationStart = false
                stopInput()
                calibration = .failed(AppStrings.calibrationInterrupted)
            } else if !playing {
                releaseIfIdle()
            }
        }
        player.onUserTransport = { [weak self] in self?.interruption.cancelPlaybackResume() }
        detector.onMeter = { [weak self] db, hz in
            self?.levelDB = db
            self?.peakHz = hz
        }
        detector.onCount = { [weak self] count in self?.pulseCount = count }
        detector.onCommand = { [weak self] command in self?.execute(command) }
        detector.onCalibration = { [weak self] phase in
            self?.calibration = phase
            if case .complete(let recommended) = phase { self?.settings = recommended }
        }
    }

    func reportError(_ message: String) {
        errorMessage = message
    }

    func restoreMonitoringIfNeeded() {
        guard !restored else { return }
        restored = true
        if UserDefaults.standard.bool(forKey: Self.monitoringKey) { setMonitoring(true) }
    }

    func setMonitoring(_ enabled: Bool) {
        monitoringEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.monitoringKey)
        if enabled {
            requestInput()
        } else if !calibrationOpen {
            stopInput()
        }
    }

    func beginCalibration() {
        calibrationOpen = true
        needsCalibrationStart = true
        calibration = .idle
        interruption.cancelPlaybackResume()
        player.pause()
        tone.reset()
        if isListening {
            startCalibrationIfNeeded()
        } else {
            requestInput()
        }
    }

    func cancelCalibration() {
        calibrationOpen = false
        needsCalibrationStart = false
        detector.cancelCalibration()
        calibration = .idle
        if !monitoringEnabled {
            stopInput()
        } else if isListening {
            statusText = AppStrings.listening
        } else if !interruption.active {
            requestInput()
        }
    }

    private func startCalibrationIfNeeded() {
        guard calibrationOpen, needsCalibrationStart else { return }
        needsCalibrationStart = false
        statusText = AppStrings.calibrating
        detector.beginCalibration()
    }

    private func requestInput() {
        permissionTask?.cancel()
        routeTask?.cancel()
        routeTask = nil
        restartTimes.removeAll()
        statusText = AppStrings.requestingMic
        permissionTask = Task { [weak self] in
            guard let self else { return }
            let granted = await session.requestMicrophone()
            guard !Task.isCancelled, wantsInput else { return }
            permissionTask = nil
            permissionGranted = granted
            guard granted else {
                inputFailed(AppStrings.micDenied)
                return
            }
            // A fresh, explicit request can recover from an interruption with no end notification.
            interruption.finish(allowed: false)
            startInput()
        }
    }

    private func startInput() {
        guard wantsInput, !interruption.active else { return }
        do {
            statusText = AppStrings.connecting
            try session.activate(monitoring: true)
            routeName = session.routeName
            try detector.start()
            isListening = true
            statusText = calibrationOpen ? AppStrings.calibrating : AppStrings.listening
            startCalibrationIfNeeded()
        } catch DetectorError.analyzerUnavailable {
            inputFailed(AppStrings.analyzerUnavailable)
        } catch {
            isListening = false
            // A newly connected input may report a zero sample rate until the route settles.
            scheduleRecovery()
        }
    }

    private func stopInput() {
        permissionTask?.cancel()
        permissionTask = nil
        routeTask?.cancel()
        routeTask = nil
        tone.reset()
        detector.stop()
        isListening = false
        statusText = AppStrings.micOff
        restoreOutput()
    }

    private func inputFailed(_ message: String) {
        monitoringEnabled = false
        UserDefaults.standard.set(false, forKey: Self.monitoringKey)
        needsCalibrationStart = false
        stopInput()
        statusText = AppStrings.micUnavailable
        if calibrationOpen { calibration = .failed(message) }
        else { reportError(message) }
    }

    private func restoreOutput() {
        if player.isPlaying {
            do { try session.activate(monitoring: false) }
            catch {
                player.pause()
                reportError(AppStrings.playbackFailed)
            }
        } else {
            session.deactivate()
        }
        routeName = session.routeName
    }

    private func releaseIfIdle() {
        if !player.isPlaying && !wantsInput { session.deactivate() }
    }

    private func execute(_ command: PulseCommand) {
        guard isListening, monitoringEnabled, !calibrationOpen, !player.tracks.isEmpty else { return }
        switch command {
        case .toggle: player.toggle()
        case .next: player.next()
        case .previous: player.previous()
        }
        if settings.confirmationTone {
            tone.play { duration in
                detector.suppress(for: duration + session.outputLatency)
            }
        }
    }

    // Coalesce route and engine notifications. Starting the engine can itself post a
    // change, so only repair an invalid engine and cap attempts within a rolling interval.
    private func scheduleRecovery() {
        guard routeTask == nil, permissionTask == nil, !interruption.active,
              monitoringEnabled || needsCalibrationStart || isListening else { return }
        routeTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            guard let self else { return }
            routeTask = nil
            guard wantsInput, !interruption.active else { return }
            session.selectInput()
            routeName = session.routeName
            guard !isListening || detector.needsRestart else { return }
            let now = ProcessInfo.processInfo.systemUptime
            restartTimes.removeAll { now - $0 > 5 }
            guard restartTimes.count < 3 else {
                inputFailed(AppStrings.micFormatUnavailable)
                return
            }
            restartTimes.append(now)
            startInput()
        }
    }

    private func handle(_ event: AudioSessionManager.Event) {
        switch event {
        case .routeChanged(let headphonesRemoved):
            routeName = session.routeName
            if headphonesRemoved {
                // Drop pending gestures so an unplug cannot trigger playback through the speaker.
                detector.suppress(for: 0.4)
                interruption.cancelPlaybackResume()
                player.pause()
            }
            scheduleRecovery()
        case .engineChanged(let engine):
            if engine === detector.engine { scheduleRecovery() }
        case .interrupted:
            interruption.begin(playing: player.isPlaying)
            routeTask?.cancel()
            routeTask = nil
            permissionTask?.cancel()
            permissionTask = nil
            player.pause()
            tone.reset()
            detector.stop()
            isListening = false
            if wantsInput { statusText = AppStrings.micInterrupted }
            if calibrationOpen {
                needsCalibrationStart = false
                calibration = .failed(AppStrings.calibrationInterrupted)
            }
        case .ended(let allowed):
            guard interruption.active else { return }
            let resumePlayback = interruption.finish(allowed: allowed)
            if allowed && monitoringEnabled {
                if permissionGranted { startInput() } else { requestInput() }
            } else if monitoringEnabled {
                setMonitoring(false)
                statusText = AppStrings.paused
            } else {
                statusText = AppStrings.micOff
            }
            if resumePlayback { player.resume() }
        case .reset:
            let wasActive = wantsInput || player.isPlaying || interruption.active
            interruption = InterruptionState()
            player.resetAfterMediaServicesReset()
            detector.resetAfterMediaServicesReset()
            // Media services reset invalidates every audio object. Wait for a user action.
            if wasActive { inputFailed(AppStrings.audioReset) }
        }
    }
}
