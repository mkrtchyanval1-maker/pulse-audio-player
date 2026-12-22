import Foundation

/// Uses the same frames as live detection, with the frequency filter disabled.
struct PulseCalibration {
    enum State: Equatable {
        case ambient(Double)
        case pulses(Int)
        case complete(DetectorSettings)
        case tooLoud
    }

    private(set) var state: State = .ambient(0)
    private var start: TimeInterval?
    private var ambient = [Double]()
    private var gate = PulseGate()
    private var probe = DetectorSettings(mode: .amplitude)
    private var nextPulse = 0.0
    private var strongest: DetectorFrame?
    private var peakDeadline = 0.0
    private var peaks = [Double]()

    mutating func ingest(_ frame: DetectorFrame, settings: DetectorSettings) {
        guard frame.time.isFinite, frame.db.isFinite, frame.hz.isFinite else { return }
        switch state {
        case .ambient:
            if start == nil { start = frame.time }
            let elapsed = frame.time - (start ?? frame.time)
            if elapsed < 2 {
                if ambient.count < 512 { ambient.append(frame.db) }
                state = .ambient(min(1, max(0, elapsed / 2)))
                return
            }

            // The upper quartile resists occasional knocks and momentary silence.
            ambient.sort()
            let floorDB = ambient[ambient.count * 3 / 4]
            guard floorDB <= -16 else {
                state = .tooLoud
                return
            }
            probe.thresholdDB = max(DetectorSettings.thresholdRange.lowerBound, (floorDB + 12).rounded())
            nextPulse = frame.time + 0.15
            state = .pulses(0)

        case .pulses:
            let edge = gate.triggered(by: frame, settings: probe, isPlaying: false)
            if let best = strongest {
                // Use the strongest frame in the attack, not the first barely audible one.
                if frame.time < peakDeadline {
                    if frame.db > best.db { strongest = frame }
                    return
                }
                strongest = nil
                guard best.hz > 0 else { return }
                peaks.append(best.hz)
                state = peaks.count == 3 ? .complete(recommendation(from: settings)) : .pulses(peaks.count)
            } else if edge && frame.time >= nextPulse {
                strongest = frame
                peakDeadline = frame.time + 0.09
                nextPulse = frame.time + 0.30
            }

        case .complete, .tooLoud:
            break
        }
    }

    private func recommendation(from settings: DetectorSettings) -> DetectorSettings {
        var result = settings
        result.thresholdDB = probe.thresholdDB
        let center = (peaks.sorted()[1] / 10).rounded() * 10
        result.targetHz = center
        let spread = peaks.map { abs($0 - center) }.max() ?? 0
        let margin = max(100, center * 0.12)
        result.bandwidthHz = ((spread + margin) / 10).rounded(.up) * 10
        return result.sanitized
    }
}
