import Foundation
import XCTest
@testable import PulseCore

final class PulseGestureRecognizerTests: XCTestCase {
    func testSinglePulseExpiresOnceEvenInSilence() {
        var recognizer = PulseGestureRecognizer()
        XCTAssertNil(recognizer.registerPulse(at: 1))
        XCTAssertEqual(recognizer.count, 1)
        XCTAssertNil(recognizer.advance(to: 1.799))
        XCTAssertEqual(recognizer.advance(to: 1.8), .toggle)
        XCTAssertEqual(recognizer.count, 0)
        XCTAssertNil(recognizer.deadline)
        XCTAssertNil(recognizer.advance(to: 3))
    }

    func testCooldownAndDeadlineUseLastAcceptedPulse() {
        var recognizer = PulseGestureRecognizer()
        XCTAssertNil(recognizer.registerPulse(at: 0))
        XCTAssertNil(recognizer.registerPulse(at: 0.149))
        XCTAssertEqual(recognizer.count, 1)
        XCTAssertNil(recognizer.registerPulse(at: 0.150))
        XCTAssertEqual(recognizer.count, 2)
        XCTAssertNil(recognizer.registerPulse(at: 0.2))
        XCTAssertEqual(recognizer.deadline ?? -1, 0.95, accuracy: 1e-9)
        XCTAssertNil(recognizer.advance(to: 0.8))
        XCTAssertEqual(recognizer.advance(to: 0.95), .next)
    }

    func testThreePulsesUseConfiguredTiming() {
        var settings = DetectorSettings()
        settings.cooldownMS = 80
        settings.groupingMS = 350
        var recognizer = PulseGestureRecognizer(settings: settings)
        XCTAssertNil(recognizer.registerPulse(at: 1))
        XCTAssertNil(recognizer.registerPulse(at: 1.10))
        XCTAssertNil(recognizer.registerPulse(at: 1.40))
        XCTAssertNil(recognizer.advance(to: 1.74))
        XCTAssertEqual(recognizer.advance(to: 1.75), .previous)
    }

    func testOverflowCancelsWholeGroupThenRecovers() {
        var recognizer = PulseGestureRecognizer()
        for i in 0..<8 {
            XCTAssertNil(recognizer.registerPulse(at: Double(i) * 0.2))
        }
        XCTAssertEqual(recognizer.count, 4)
        XCTAssertNil(recognizer.advance(to: 2.2))
        XCTAssertEqual(recognizer.count, 0)
        XCTAssertNil(recognizer.registerPulse(at: 3))
        XCTAssertEqual(recognizer.advance(to: 3.8), .toggle)
    }

    func testBoundaryStartsNewGroupEvenIfTimerIsLate() {
        var recognizer = PulseGestureRecognizer()
        XCTAssertNil(recognizer.registerPulse(at: 0))
        XCTAssertEqual(recognizer.registerPulse(at: 0.8), .toggle)
        XCTAssertEqual(recognizer.count, 1)
        XCTAssertNil(recognizer.registerPulse(at: .nan))
        XCTAssertNil(recognizer.registerPulse(at: 0.2))
        XCTAssertNil(recognizer.advance(to: .infinity))
        XCTAssertEqual(recognizer.advance(to: 1.6), .toggle)
    }

    func testFrequencyRequiresThresholdAndBandThenQuietToRearm() {
        let settings = DetectorSettings()
        var gate = PulseGate()
        func trigger(_ time: Double, _ db: Double, _ hz: Double) -> Bool {
            gate.triggered(by: DetectorFrame(time: time, db: db, hz: hz),
                           settings: settings, isPlaying: false)
        }
        XCTAssertFalse(trigger(0, -32, 1500))
        XCTAssertFalse(trigger(0.1, -20, 1099))
        XCTAssertTrue(trigger(0.2, -20, 1100))
        XCTAssertFalse(trigger(0.5, -20, 2200))
        XCTAssertFalse(trigger(0.8, -20, 1500))
        XCTAssertFalse(trigger(1, -36, 0))
        XCTAssertFalse(trigger(1.01, -20, 1500))
        XCTAssertFalse(trigger(1.1, -40, 0))
        XCTAssertFalse(trigger(1.13, -40, 0))
        XCTAssertTrue(trigger(1.2, -20, 1900))
    }

    func testAmplitudeOnlyAndPlaybackBoost() {
        var settings = DetectorSettings(mode: .amplitude)
        settings.raiseWhilePlaying = true
        var gate = PulseGate()
        let pulse = DetectorFrame(time: 0, db: -28, hz: 7000)
        XCTAssertFalse(gate.triggered(by: pulse, settings: settings, isPlaying: true))
        XCTAssertTrue(gate.triggered(by: pulse, settings: settings, isPlaying: false))
    }

    func testGateWaitsForSilenceAfterConfirmationTone() {
        var gate = PulseGate(armed: false)
        let settings = DetectorSettings()
        func trigger(_ time: Double, _ db: Double) -> Bool {
            gate.triggered(by: DetectorFrame(time: time, db: db, hz: 1500),
                           settings: settings, isPlaying: false)
        }
        XCTAssertFalse(trigger(0, -10))
        XCTAssertFalse(trigger(0.9, -10))
        XCTAssertFalse(trigger(1, -50))
        XCTAssertFalse(trigger(1.04, -50))
        XCTAssertTrue(trigger(1.1, -10))
    }

    func testSettingsPersistenceAndBounds() throws {
        var settings = DetectorSettings(mode: .amplitude)
        settings.confirmationTone = true
        settings.raiseWhilePlaying = true
        let data = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(DetectorSettings.self, from: data), settings)
        settings.cooldownMS = 600
        settings.groupingMS = 300
        settings.thresholdDB = .nan
        XCTAssertEqual(settings.sanitized.cooldownMS, 500)
        XCTAssertEqual(settings.sanitized.groupingMS, 550)
        XCTAssertEqual(settings.sanitized.thresholdDB, -32)
    }

    func testCalibrationIgnoresAmbientOutliersAndMeasuresDistinctAttacks() {
        let settings = DetectorSettings(confirmationTone: true)
        var calibration = PulseCalibration()
        func send(_ time: Double, _ db: Double, _ hz: Double = 0) {
            calibration.ingest(DetectorFrame(time: time, db: db, hz: hz), settings: settings)
        }
        for index in 0..<100 {
            send(Double(index) / 50, index % 10 == 0 ? -20 : -56)
        }
        send(2, -56)
        XCTAssertEqual(calibration.state, .pulses(0))
        for index in 0..<3 {
            let time = 2.2 + Double(index) * 0.5
            send(time, -38, 800)
            send(time + 0.03, -18, 1400 + Double(index) * 100)
            send(time + 0.06, -56)
            send(time + 0.11, -56)
        }
        guard case .complete(let recommendation) = calibration.state else {
            return XCTFail("Expected three separate pulses to finish calibration")
        }
        XCTAssertEqual(recommendation.thresholdDB, -44)
        XCTAssertEqual(recommendation.targetHz, 1500)
        XCTAssertEqual(recommendation.bandwidthHz, 280)
        XCTAssertTrue(recommendation.confirmationTone)
    }

    func testCalibrationRejectsClippingAndSustainedSound() {
        let settings = DetectorSettings()
        var loud = PulseCalibration()
        var sustained = PulseCalibration()
        for index in 0...250 {
            let time = Double(index) / 50
            loud.ingest(DetectorFrame(time: time, db: -6, hz: 1000), settings: settings)
            let db = time < 2.2 ? -54.0 : -18.0
            sustained.ingest(DetectorFrame(time: time, db: db, hz: 1000), settings: settings)
        }
        XCTAssertEqual(loud.state, .tooLoud)
        XCTAssertEqual(sustained.state, .pulses(1))
    }
}
