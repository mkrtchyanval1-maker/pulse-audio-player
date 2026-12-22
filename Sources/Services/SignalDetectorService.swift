import AVFAudio
import Foundation

enum CalibrationPhase: Equatable {
    case idle, ambient(Double), pulses(Int), complete(DetectorSettings), failed(String)
}

enum DetectorError: LocalizedError {
    case invalidFormat, analyzerUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidFormat: return AppStrings.micFormatUnavailable
        case .analyzerUnavailable: return AppStrings.analyzerUnavailable
        }
    }
}

@MainActor
final class SignalDetectorService {
    var settings = DetectorSettings() {
        didSet {
            if settings != oldValue { resetRecognition() }
        }
    }
    var isPlaying = false
    var onMeter: ((Double, Double) -> Void)?
    var onCount: ((Int) -> Void)?
    var onCommand: ((PulseCommand) -> Void)?
    var onCalibration: ((CalibrationPhase) -> Void)?

    private(set) var engine = AVAudioEngine()
    private var pipeline: MicrophonePipeline?
    private var tapNode: AVAudioInputNode?
    private var channels: AVAudioChannelCount = 0
    private var timer: DispatchSourceTimer?
    private var recognizer = PulseGestureRecognizer()
    private var gate = PulseGate()
    private var suppressedUntil: TimeInterval = 0
    private var lastDelivery: TimeInterval = 0
    private var meterPeak: DetectorFrame?
    private var nextMeterUpdate: TimeInterval = 0

    private var calibration: PulseCalibration?
    private var calibrationStarted: TimeInterval?
    private var calibrationPhase = CalibrationPhase.idle

    var needsRestart: Bool {
        guard let pipeline, engine.isRunning else { return true }
        let format = engine.inputNode.outputFormat(forBus: 0)
        return format.sampleRate != pipeline.sampleRate || format.channelCount != channels
            || format.commonFormat != .pcmFormatFloat32
    }

    func start() throws {
        guard needsRestart else { return }
        stop()
        let input = engine.inputNode
        let hardware = input.inputFormat(forBus: 0)
        let format = input.outputFormat(forBus: 0)
        guard hardware.sampleRate > 0, hardware.channelCount > 0,
              format.sampleRate.isFinite, format.sampleRate > 0, format.sampleRate <= 384_000,
              format.channelCount > 0, format.commonFormat == .pcmFormatFloat32
        else { throw DetectorError.invalidFormat }

        let pipeline = try MicrophonePipeline(sampleRate: format.sampleRate)
        try pipeline.install(on: input)
        tapNode = input
        channels = format.channelCount
        do {
            engine.prepare()
            try engine.start()
        } catch {
            stop()
            throw error
        }
        self.pipeline = pipeline
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(25), leeway: .milliseconds(4))
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.tick() }
        }
        self.timer = timer
        timer.activate()
    }

    func stop() {
        timer?.cancel()
        timer = nil
        if engine.isRunning { engine.stop() }
        tapNode?.removeTap(onBus: 0)
        tapNode = nil
        pipeline = nil
        resetRecognition()
        meterPeak = nil
        nextMeterUpdate = 0
        onMeter?(-100, 0)
        if calibration != nil {
            calibration = nil
            setCalibrationPhase(.failed(AppStrings.calibrationInterrupted))
        }
    }

    func resetAfterMediaServicesReset() {
        stop()
        engine = AVAudioEngine()
    }

    func suppress(for seconds: TimeInterval) {
        suppressedUntil = max(suppressedUntil, MicrophonePipeline.now + seconds)
        resetRecognition()
        // A sustained sound spanning the chime must not become a second command.
        gate = PulseGate(armed: false)
    }

    func beginCalibration() {
        resetRecognition()
        calibrationPhase = .idle
        calibrationStarted = MicrophonePipeline.now
        guard pipeline != nil, engine.isRunning else {
            calibration = nil
            setCalibrationPhase(.failed(AppStrings.calibrationInterrupted))
            return
        }
        calibration = PulseCalibration()
        setCalibrationPhase(.ambient(0))
    }

    func cancelCalibration() {
        calibration = nil
        calibrationStarted = nil
        setCalibrationPhase(.idle)
        resetRecognition()
    }

    private func resetRecognition() {
        let hadPulses = recognizer.count > 0
        gate = PulseGate()
        recognizer = PulseGestureRecognizer(settings: settings)
        // Ignore queued samples captured under different settings or before a restart.
        suppressedUntil = max(suppressedUntil, MicrophonePipeline.now)
        if hadPulses { onCount?(0) }
    }

    private func tick() {
        guard let pipeline else { return }
        let now = MicrophonePipeline.now
        let frames = pipeline.takeFrames()
        if let first = frames.first, now - first.time > 1 {
            resetRecognition() // Never replay old gestures after a long UI stall.
            return
        }
        if !frames.isEmpty { lastDelivery = now }

        for frame in frames {
            guard frame.time.isFinite, frame.db.isFinite, frame.hz.isFinite else { continue }
            if frame.db > (meterPeak?.db ?? -.infinity) { meterPeak = frame }
            guard frame.time > suppressedUntil else { continue }
            if calibrationStarted != nil {
                calibration?.ingest(frame, settings: settings)
                continue
            }
            let oldCount = recognizer.count
            let command: PulseCommand?
            if gate.triggered(by: frame, settings: settings, isPlaying: isPlaying) {
                command = recognizer.registerPulse(at: frame.time)
            } else {
                command = recognizer.advance(to: frame.time)
            }
            if oldCount != recognizer.count { onCount?(recognizer.count) }
            if let command { onCommand?(command) }
            guard self.pipeline === pipeline else { return }
        }

        // Use sample timestamps while batches arrive, so a pulse near the deadline
        // cannot be split off merely because it is waiting in the next hardware tap.
        if now - lastDelivery > 0.17, let deadline = recognizer.deadline, now >= deadline {
            let command = recognizer.advance(to: now)
            onCount?(0)
            if let command { onCommand?(command) }
        }
        if now >= nextMeterUpdate {
            nextMeterUpdate = now + 0.08
            if let peak = meterPeak {
                onMeter?(peak.db, peak.hz)
                meterPeak = nil
            }
            updateCalibration(now: now)
        }
    }

    private func updateCalibration(now: TimeInterval) {
        guard let started = calibrationStarted, let state = calibration?.state else { return }
        switch state {
        case .complete(let recommendation):
            calibration = nil
            setCalibrationPhase(.complete(recommendation))
        case .tooLoud:
            calibration = nil
            setCalibrationPhase(.failed(AppStrings.calibrationTooLoud))
        case .ambient, .pulses:
            if now - started > 30 {
                calibration = nil
                setCalibrationPhase(.failed(AppStrings.calibrationTimedOut))
            } else if case .ambient(let progress) = state {
                setCalibrationPhase(.ambient(progress))
            } else if case .pulses(let count) = state {
                setCalibrationPhase(.pulses(count))
            }
        }
        // The sheet keeps commands suspended until cancelCalibration() dismisses it.
    }

    private func setCalibrationPhase(_ phase: CalibrationPhase) {
        guard calibrationPhase != phase else { return }
        calibrationPhase = phase
        onCalibration?(phase)
    }
}
