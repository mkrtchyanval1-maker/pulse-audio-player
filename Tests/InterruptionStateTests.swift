import XCTest
@testable import PulseCore

final class InterruptionStateTests: XCTestCase {
    func testOnlyResumePreviouslyPlayingAudioOnceWithPermission() {
        var state = InterruptionState()
        XCTAssertFalse(state.finish(allowed: true))
        state.begin(playing: false)
        XCTAssertFalse(state.finish(allowed: true))
        state.begin(playing: true)
        XCTAssertFalse(state.finish(allowed: false))
        state.begin(playing: true)
        state.begin(playing: false)
        XCTAssertTrue(state.finish(allowed: true))
        XCTAssertFalse(state.finish(allowed: true))
        XCTAssertFalse(state.active)
    }

    func testTransportChangeOrDisconnectedHeadphonesCancelResume() {
        var state = InterruptionState()
        state.begin(playing: true)
        state.cancelPlaybackResume()
        state.begin(playing: false)
        XCTAssertFalse(state.finish(allowed: true))
    }
}
