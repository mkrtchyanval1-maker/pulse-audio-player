# Pulse Audio Player

An offline SwiftUI player for iPhone and iPad running iOS 16 or later. Playback works without microphone access. Pulse analyzes microphone input on the device and never stores or transmits the recording. The app uses only Apple frameworks.

## Build from Windows

1. Extract the project ZIP and open the folder containing `project.yml`. If you want your own bundle ID, change only `PRODUCT_BUNDLE_IDENTIFIER` in that file.
2. Create an empty GitHub repository with `main` as the default branch. Use GitHub Desktop or Git to commit and push the project **contents** at the repository root. Include the hidden `.github/workflows/build-ios.yml`. Check that GitHub shows `.github`, `Sources`, `Tests` and `project.yml` together at the top level.
3. A push to `main` starts a build. To [run it manually](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow), choose **Actions → Build unsigned iOS app → Run workflow → main**. Enable Actions if prompted.
4. Open the successful run. Under **Artifacts**, download **PulseAudioPlayer-unsigned**. Extract the downloaded ZIP to get `PulseAudioPlayer-unsigned.ipa`. Keep the IPA intact.

The macOS runner executes `swift test`, installs [XcodeGen](https://github.com/yonaskolb/XcodeGen) if needed, generates the Xcode project and builds Release for a physical device. It packages `Payload/PulseAudioPlayer.app` without signing. No Apple credentials or repository secrets are used by the build.

## Install on iOS

The IPA needs a signature before iOS will run it. Use either method on your Windows PC with your own Apple account.

- **[Sideloadly](https://sideloadly.io/)** — Follow the Windows prerequisites, connect and trust your device over USB, select the device, drag in the IPA and choose Start to re-sign and install.
- **[AltStore Classic](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows)** — Set up AltServer on Windows and install AltStore on the device. Save the IPA to Files on the device. Keep AltServer reachable, open **My Apps → +** in AltStore and select the IPA to re-sign and install.

On the device, enable **Settings → Privacy & Security → Developer Mode** and restart and confirm when prompted. If required, trust your own developer profile under **Settings → General → VPN & Device Management**. Refresh the app before its signature expires.

## Play and calibrate

- In **Playlist → Import Audio**, choose MP3, M4A, WAV, AAC or FLAC files. Tap a row to play, drag in Edit mode to reorder and swipe to remove the app’s copy. The app keeps independent copies in `Documents/Audio/` and atomically saves the queue in `Documents/playlist.json`.
- Choose **Detector → Calibrate**. Allow microphone access, stay quiet for two seconds, then repeat the same short sound three times with a half-second gap. Calibration pauses playback and saves the background level plus a 12 dB margin, the median peak and a band covering the samples, within slider limits.
- Enable **Pulse detection** on Player or Detector. The route badge identifies the active audio hardware. One pulse toggles playback, two skip forward, three go back and four or more cancel. Defaults are a 150 ms cooldown and an 800 ms wait after the last accepted pulse. Allow a quiet gap between pulses.
- Frequency mode checks both level and dominant pitch. Amplitude only accepts any pitch. For false triggers from music, use headphones, raise the threshold during playback or recalibrate on the current route. A confirmation tone suppresses detection through the chime and a 200 ms tail.

Active audio can continue with the screen locked. Continuous listening uses battery. Bluetooth hands-free mode can reduce playback quality while the headset mic is active. Switch off detection to release the mic and return to ordinary playback. Pulse remembers the switch and detector settings across launches.

## Development and checks

Use Swift 5.9 or later. Run `swift test` at the root to test timing, calibration, interruption decisions and playlist storage without an iOS SDK. On a Mac with Xcode 15 or later, run `brew install xcodegen`, `xcodegen generate` and open `PulseAudioPlayer.xcodeproj`. XcodeGen is a build tool only.

For device verification, try permission denial and recovery, changing the headset mid-track, incoming calls, lock-screen controls, automatic track wrap and pulse commands during silent and loud passages. Check that unplugging headphones pauses playback, a sustained sound counts once and a confirmation tone cannot trigger another command.
