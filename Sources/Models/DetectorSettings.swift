import Foundation

struct DetectorSettings: Codable, Equatable, Sendable {
    enum Mode: String, Codable, CaseIterable, Sendable {
        case frequency
        case amplitude
    }

    var mode: Mode = .frequency
    var thresholdDB = -32.0
    var targetHz = 1500.0
    var bandwidthHz = 400.0
    var cooldownMS = 150.0
    var groupingMS = 800.0
    var confirmationTone = false
    var raiseWhilePlaying = false

    static let thresholdRange = -80.0 ... -2.0
    static let targetRange = 80.0 ... 10_000.0
    static let bandwidthRange = 20.0 ... 5000.0
    static let cooldownRange = 50.0 ... 500.0
    static let groupingRange = 300.0 ... 2000.0
    static let playbackBoost = 6.0

    func effectiveThreshold(isPlaying: Bool) -> Double {
        let boost = raiseWhilePlaying && isPlaying ? Self.playbackBoost : 0
        return min(Self.thresholdRange.upperBound, thresholdDB + boost)
    }

    /// Keep at least one usable gap between the cooldown and the group deadline.
    var sanitized: Self {
        func clamp(_ value: Double, to range: ClosedRange<Double>, fallback: Double) -> Double {
            guard value.isFinite else { return fallback }
            return min(range.upperBound, max(range.lowerBound, value))
        }

        var result = self
        let defaults = Self()
        result.thresholdDB = clamp(thresholdDB, to: Self.thresholdRange, fallback: defaults.thresholdDB)
        result.targetHz = clamp(targetHz, to: Self.targetRange, fallback: defaults.targetHz)
        result.bandwidthHz = clamp(bandwidthHz, to: Self.bandwidthRange, fallback: defaults.bandwidthHz)
        result.cooldownMS = clamp(cooldownMS, to: Self.cooldownRange, fallback: defaults.cooldownMS)
        result.groupingMS = max(
            result.cooldownMS + 50,
            clamp(groupingMS, to: Self.groupingRange, fallback: defaults.groupingMS)
        )
        return result
    }
}
