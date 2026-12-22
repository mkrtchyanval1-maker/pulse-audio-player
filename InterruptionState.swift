/// Separate the user's playback intent from the system's permission to resume.
struct InterruptionState {
    private(set) var active = false
    private var resumePending = false

    mutating func begin(playing: Bool) {
        guard !active else { return }
        active = true
        resumePending = playing
    }

    mutating func cancelPlaybackResume() {
        resumePending = false
    }

    @discardableResult
    mutating func finish(allowed: Bool) -> Bool {
        defer { self = InterruptionState() }
        return active && allowed && resumePending
    }
}
