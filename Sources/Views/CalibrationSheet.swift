import SwiftUI
import UIKit

@MainActor
struct CalibrationSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                HStack {
                    Text(AppStrings.calibration)
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { dismiss() } label: {
                        Text(completed ? AppStrings.done : AppStrings.cancel)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }
                RouteBadge(name: app.routeName)
                phase
            }
            .frame(maxWidth: 500)
            .padding(22)
            .frame(maxWidth: .infinity)
        }
        .background(PulseStyle.canvas.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .onAppear {
            if case .idle = app.calibration { app.beginCalibration() }
        }
    }

    private var completed: Bool {
        if case .complete = app.calibration { return true }
        return false
    }

    @ViewBuilder private var phase: some View {
        switch app.calibration {
        case .idle:
            ProgressView(AppStrings.starting)
        case .ambient(let progress):
            message("ear", AppStrings.ambient, AppStrings.ambientHelp)
            ProgressView(value: min(1, max(0, progress)))
                .accessibilityLabel(AppStrings.ambient)
            LiveMeter(threshold: nil)
        case .pulses(let count):
            message("waveform", AppStrings.sample, AppStrings.sampleHelp)
            HStack(spacing: 20) {
                ForEach(1...3, id: \.self) { index in
                    Image(systemName: index <= count ? "checkmark.circle.fill" : "\(index).circle")
                        .font(.system(size: 44))
                        .foregroundStyle(index <= count ? PulseStyle.mint : PulseStyle.secondary)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(AppStrings.progress(count))
            LiveMeter(threshold: nil)
        case .complete(let settings):
            message("checkmark.circle.fill", AppStrings.saved, AppStrings.savedHelp)
            VStack(spacing: 14) {
                LabeledContent(AppStrings.threshold, value: AppStrings.db(settings.thresholdDB))
                LabeledContent(AppStrings.target, value: AppStrings.hz(settings.targetHz))
                LabeledContent(AppStrings.bandwidth, value: AppStrings.band(settings.bandwidthHz))
            }
            .monospacedDigit()
            .pulsePanel()
            Button(AppStrings.recalibrate) { app.beginCalibration() }
                .buttonStyle(.bordered)
                .controlSize(.large)
        case .failed(let reason):
            message("exclamationmark.circle", AppStrings.failed, reason)
            if reason == AppStrings.micDenied {
                Button(AppStrings.systemSettings) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            Button(AppStrings.retry) { app.beginCalibration() }
                .buttonStyle(.bordered)
                .controlSize(.large)
        }
    }

    private func message(_ symbol: String, _ title: String, _ detail: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 54))
                .foregroundStyle(PulseStyle.gradient)
                .accessibilityHidden(true)
            Text(title)
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .foregroundStyle(PulseStyle.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(.vertical, 12)
    }
}
