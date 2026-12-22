import SwiftUI

@MainActor
struct DetectorSettingsView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject var player: AudioPlayerService
    @State private var showCalibration = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(AppStrings.detector)
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                MicrophonePanel(threshold: app.settings.effectiveThreshold(isPlaying: player.isPlaying)) {
                    Button { showCalibration = true } label: {
                        Label(AppStrings.calibrate, systemImage: "waveform.circle.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    footnote(AppStrings.calibrationHelp)
                    footnote(AppStrings.monitoringHelp)
                }
                mode
                sensitivity
                timing
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(AppStrings.tone, isOn: $app.settings.confirmationTone)
                        .font(.headline)
                    footnote(AppStrings.toneHelp)
                }
                .pulsePanel()
            }
            .frame(maxWidth: 550)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .background(PulseStyle.canvas.ignoresSafeArea())
        .sheet(isPresented: $showCalibration, onDismiss: { app.cancelCalibration() }) {
            CalibrationSheet()
        }
    }

    private var mode: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading(AppStrings.mode)
            if typeSize.isAccessibilitySize {
                modePicker.pickerStyle(.menu)
            } else {
                modePicker.pickerStyle(.segmented)
            }
            footnote(app.settings.mode == .frequency ? AppStrings.frequencyHelp : AppStrings.amplitudeHelp)
        }
        .pulsePanel()
    }

    private var modePicker: some View {
        Picker(AppStrings.mode, selection: $app.settings.mode) {
            Text(AppStrings.frequency).tag(DetectorSettings.Mode.frequency)
            Text(AppStrings.amplitude).tag(DetectorSettings.Mode.amplitude)
        }
    }

    private var sensitivity: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading(AppStrings.sensitivity)
            control(AppStrings.threshold, value: $app.settings.thresholdDB,
                    range: DetectorSettings.thresholdRange, step: 1, format: AppStrings.db)
            footnote(AppStrings.thresholdHelp)
            if app.settings.mode == .frequency {
                control(AppStrings.target, value: $app.settings.targetHz,
                        range: DetectorSettings.targetRange, step: 10, format: AppStrings.hz)
                control(AppStrings.bandwidth, value: $app.settings.bandwidthHz,
                        range: DetectorSettings.bandwidthRange, step: 10, format: AppStrings.band)
            }
            Divider()
            Toggle(AppStrings.playbackBoost, isOn: $app.settings.raiseWhilePlaying)
            footnote(AppStrings.playbackBoostHelp)
        }
        .pulsePanel()
    }

    private var timing: some View {
        let lowerBound = max(DetectorSettings.groupingRange.lowerBound, app.settings.cooldownMS + 50)
        return VStack(alignment: .leading, spacing: 14) {
            heading(AppStrings.timing)
            control(AppStrings.cooldown, value: Binding(
                get: { app.settings.cooldownMS },
                set: { value in
                    var updated = app.settings
                    updated.cooldownMS = value
                    app.settings = updated.sanitized
                }
            ), range: DetectorSettings.cooldownRange, step: 10, format: AppStrings.ms)
            footnote(AppStrings.cooldownHelp)
            control(AppStrings.grouping, value: $app.settings.groupingMS,
                    range: lowerBound...DetectorSettings.groupingRange.upperBound,
                    step: 10, format: AppStrings.ms)
            footnote(AppStrings.groupingHelp)
        }
        .pulsePanel()
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.headline).accessibilityAddTraits(.isHeader)
    }

    private func footnote(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(PulseStyle.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func control(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                         step: Double, format: (Double) -> String) -> some View {
        let display = format(value.wrappedValue)
        return VStack(spacing: 5) {
            LabeledContent(title) {
                Text(display)
                    .monospacedDigit()
                    .foregroundStyle(PulseStyle.mint)
            }
            .accessibilityHidden(true)
            Slider(value: value, in: range, step: step)
                .accessibilityLabel(title)
                .accessibilityValue(display)
        }
    }
}
