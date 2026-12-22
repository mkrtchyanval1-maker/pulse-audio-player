import Foundation

enum AppStrings {
    static let brand = "Pulse"
    static let player = "Player"
    static let playlist = "Playlist"
    static let detector = "Detector"
    static let done = "Done"
    static let cancel = "Cancel"
    static let retry = "Try again"
    static let errorTitle = "Something went wrong"
    static let systemSettings = "Open Settings"

    // Session and permissions
    static let systemAudio = "System audio"
    static let listening = "Listening"
    static let micOff = "Mic off"
    static let requestingMic = "Requesting access"
    static let connecting = "Connecting"
    static let calibrating = "Calibrating"
    static let micInterrupted = "Interrupted"
    static let micUnavailable = "Unavailable"
    static let micDenied = "Allow microphone access in Settings to use pulse controls. You can still play music manually."
    static let audioReset = "The audio system restarted. Press Play or turn on pulse detection again to continue."

    // Player and microphone
    static let play = "Play"
    static let pause = "Pause"
    static let next = "Next"
    static let previous = "Previous"
    static let playPause = "Play / pause"
    static let position = "Playback position"
    static let nowPlaying = "Now playing"
    static let paused = "Paused"
    static let ready = "Ready to play"
    static let route = "Audio route"
    static let monitoring = "Pulse detection"
    static let level = "Input level"
    static let peak = "Peak frequency"
    static let tooMany = "Four or more pulses · No action"
    static let firstTrack = "Play your own music"
    static let welcome = "Import audio from Files, then use short sounds to control playback hands-free."

    static func pulses(_ count: Int) -> String {
        count == 1 ? "1 pulse" : "\(count) pulses"
    }

    // Library
    static let importAudio = "Import Audio"
    static let importing = "Importing…"
    static let emptyLibrary = "No tracks yet"
    static let libraryHelp = "Choose one or more audio files. Pulse stores a local copy for offline playback."
    static let formats = "MP3 · M4A · WAV · AAC · FLAC"
    static let edit = "Edit"
    static let libraryHint = "Tap to play. Swipe to delete or use Edit to reorder."
    static let deleteHint = "Deleting removes the local copy from Pulse."

    static func trackCount(_ count: Int) -> String {
        count == 1 ? "1 track" : "\(count) tracks"
    }

    static let playlistReadError = "Couldn’t read the saved playlist. Reopen the app to try again. Your audio files are still on this device."
    static let playlistWriteError = "Couldn’t save your playlist. Check available storage and try again."
    static let audioDeleteError = "The playlist was updated, but some audio files couldn’t be removed from storage."
    static let trackUnavailable = "This track is missing or unreadable. Remove it and import the original again."
    static let noPlayableTracks = "No playable tracks found. Import audio from Files."
    static let playbackFailed = "Couldn’t start playback. Check your audio connection and try again."

    static func importFailed(_ count: Int) -> String {
        let files = count == 1 ? "file" : "files"
        return "Couldn’t import \(count) \(files). Check that the audio is accessible and in a supported format."
    }

    // Detector controls
    static let monitoringHelp = "While enabled, listening continues on the Lock Screen and starts again when you reopen Pulse. Turn it off to release the mic."
    static let mode = "Detection mode"
    static let frequency = "Frequency"
    static let amplitude = "Amplitude only"
    static let frequencyHelp = "A pulse must exceed the threshold and peak within the target frequency band."
    static let amplitudeHelp = "Any short sound above the threshold can trigger a pulse."
    static let sensitivity = "Sensitivity"
    static let threshold = "Threshold"
    static let thresholdHelp = "The white marker on the level meter shows the active threshold."
    static let target = "Target frequency"
    static let bandwidth = "Bandwidth"
    static let playbackBoost = "Raise threshold during playback"
    static let playbackBoostHelp = "Adds up to 6 dB to reduce triggers from your music."
    static let timing = "Pulse timing"
    static let cooldown = "Cooldown"
    static let cooldownHelp = "Minimum time between pulses. The grouping window stays at least 50 ms longer."
    static let grouping = "Grouping window"
    static let groupingHelp = "Wait after the last pulse before acting. Four or more pulses cancel the command."
    static let tone = "Confirmation tone"
    static let toneHelp = "Plays a short tone after a command. Detection pauses during the tone and for 200 ms afterward."

    // Calibration
    static let calibrate = "Calibrate"
    static let calibrationHelp = "Calibration pauses playback and listens to your surroundings, then samples three pulses."
    static let calibration = "Calibration"
    static let starting = "Starting microphone…"
    static let ambient = "Measuring the room"
    static let ambientHelp = "Stay quiet for two seconds while Pulse measures background noise."
    static let sample = "Make three pulses"
    static let sampleHelp = "Repeat the short sound you’ll use for control. Leave about half a second of quiet between sounds."
    static let saved = "Calibration saved"
    static let savedHelp = "Your new sensitivity settings are ready. You can fine-tune them in Detector."
    static let failed = "Calibration stopped"
    static let recalibrate = "Calibrate again"
    static let micFormatUnavailable = "The microphone is unavailable. Check your audio route and try listening again."
    static let analyzerUnavailable = "Couldn’t start sound analysis. Try enabling listening again."
    static let calibrationInterrupted = "Listening stopped during calibration. Check your microphone and try again."
    static let calibrationTooLoud = "The background is too loud. Move somewhere quieter and try again."
    static let calibrationTimedOut = "Couldn’t detect three separate pulses. Try again with louder pulses and a short pause between each one."

    static func progress(_ count: Int) -> String { "\(count) of 3 pulses" }

    // Shared display values
    static func db(_ value: Double) -> String { "\(Int(value.rounded())) dB" }
    static func hz(_ value: Double) -> String { "\(Int(value.rounded())) Hz" }
    static func band(_ value: Double) -> String { "±\(hz(value))" }
    static func ms(_ value: Double) -> String { "\(Int(value.rounded())) ms" }
    static let noPeak = "— Hz"
    static let noLevel = "— dB"

    static func time(_ seconds: Double) -> String {
        let total = seconds.isFinite ? Int(min(Double(Int32.max), max(0, seconds))) : 0
        let h = total / 3600
        let m = (total / 60) % 60
        let s = total % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%d:%02d", m, s)
    }
}
