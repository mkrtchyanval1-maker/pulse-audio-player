import Foundation

enum PulseCommand: Equatable, Sendable {
    case toggle, next, previous
}

/// All timestamps use the same monotonic clock, in seconds.
struct PulseGestureRecognizer {
    private let cooldown: TimeInterval
    private let window: TimeInterval
    private let precision: TimeInterval = 1e-9
    private var nextAllowedTime = -TimeInterval.infinity
    private(set) var deadline: TimeInterval?
    private(set) var count = 0

    init(settings: DetectorSettings = DetectorSettings()) {
        let settings = settings.sanitized
        cooldown = settings.cooldownMS / 1000
        window = settings.groupingMS / 1000
    }

    /// Returns an older completed group's command if its timer was delayed.
    /// Ignored edges never extend the deadline.
    mutating func registerPulse(at time: TimeInterval) -> PulseCommand? {
        guard time.isFinite, time + precision >= nextAllowedTime else { return nil }
        let completed = advance(to: time)
        count = min(4, count + 1)
        nextAllowedTime = time + cooldown
        deadline = time + window
        return completed
    }

    /// Called by a clock even when the microphone delivers no new samples.
    mutating func advance(to time: TimeInterval) -> PulseCommand? {
        guard time.isFinite, let deadline, time + precision >= deadline else { return nil }
        defer {
            nextAllowedTime = deadline
            self.deadline = nil
            count = 0
        }
        switch count {
        case 1: return .toggle
        case 2: return .next
        case 3: return .previous
        default: return nil // Four or more cancels the whole group.
        }
    }
}

struct DetectorFrame: Sendable {
    let time: TimeInterval
    let db: Double
    let hz: Double
}

struct PulseGate {
    private var armed: Bool
    private var quietSince: TimeInterval?

    init(armed: Bool = true) {
        self.armed = armed
    }

    mutating func triggered(by frame: DetectorFrame, settings: DetectorSettings, isPlaying: Bool) -> Bool {
        let threshold = settings.effectiveThreshold(isPlaying: isPlaying)
        if !armed {
            // Require a quiet interval. Changing spectral peaks in one loud sound
            // must not count as extra pulses, even after the cooldown expires.
            if frame.db < threshold - 3 {
                if let start = quietSince {
                    if frame.time - start >= 0.020 { armed = true }
                } else {
                    quietSince = frame.time
                }
            } else {
                quietSince = nil
            }
            return false
        }

        let inBand = frame.hz > 0 && abs(frame.hz - settings.targetHz) <= settings.bandwidthHz
        guard frame.db > threshold, settings.mode == .amplitude || inBand
        else { return false }

        armed = false
        quietSince = nil
        return true
    }
}
