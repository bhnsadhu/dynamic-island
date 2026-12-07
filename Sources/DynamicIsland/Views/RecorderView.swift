import SwiftUI

struct RecorderView: View {
    @Bindable var recorder: VoiceRecorder

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Circle().fill(recorder.isRecording ? Color.red : .white.opacity(0.35))
                            .frame(width: 5, height: 5)
                            .accessibilityHidden(true)
                        Text(heading)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    Text(recorder.formattedElapsed)
                        .font(.system(size: 43, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .tracking(-1.5)
                        .foregroundStyle(recorder.isActive ? Color.red : .white)
                        .accessibilityLabel("\(recorder.formattedElapsed) recorded")
                }
                Spacer()
                Image(systemName: recorder.isPaused ? "pause.circle" : "mic.circle")
                    .font(.system(size: 52, weight: .ultraLight))
                    .foregroundStyle(.red.opacity(0.9))
                    .accessibilityHidden(true)
            }

            HStack(spacing: 9) {
                if recorder.isActive {
                    Button(action: recorder.pauseOrResume) {
                        Label(recorder.isPaused ? "Resume" : "Pause", systemImage: recorder.isPaused ? "play.fill" : "pause.fill")
                    }
                    .buttonStyle(RecorderButtonStyle(filled: false))
                    Button(action: recorder.stop) {
                        Label("Stop & save", systemImage: "stop.fill")
                    }
                    .buttonStyle(RecorderButtonStyle())
                } else {
                    Button(action: recorder.start) {
                        Label(recorder.isRequestingPermission ? "Allow microphone…" : "Record memo", systemImage: "mic.fill")
                    }
                    .buttonStyle(RecorderButtonStyle())
                    .disabled(recorder.isRequestingPermission || recorder.isSaving)
                    if recorder.lastRecording != nil {
                        Button(action: recorder.revealLastRecording) {
                            Image(systemName: "folder")
                                .frame(width: 28, height: 28)
                                .foregroundStyle(.white.opacity(0.7))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Show last recording in Finder")
                        .help("Show last recording in Finder")
                    }
                }
                Spacer(minLength: 0)
            }

            if let error = recorder.error {
                VStack(alignment: .leading, spacing: 3) {
                    Text(error)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                        .help(error)
                    if recorder.permissionDenied {
                        Button("Open Microphone Settings", action: recorder.openMicrophoneSettings)
                            .foregroundStyle(.white.opacity(0.85))
                            .buttonStyle(.plain)
                    }
                }
                .font(.system(size: 10))
            } else {
                Text(recorder.isActive ? "Microphone audio · Saved on this Mac" : "Capture a thought. Saved as an audio file on this Mac.")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private var heading: String {
        if recorder.isRequestingPermission { return "WAITING FOR MICROPHONE ACCESS" }
        if recorder.isSaving { return "SAVING RECORDING" }
        if recorder.isPaused { return "RECORDING PAUSED" }
        if recorder.isRecording { return "RECORDING" }
        return "VOICE MEMO"
    }
}

private struct RecorderButtonStyle: ButtonStyle {
    var filled = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 14)
            .frame(height: 32)
            .foregroundStyle(.white)
            .background(filled ? Color.red.opacity(0.85) : .white.opacity(0.12), in: Capsule())
            .opacity(!isEnabled ? 0.45 : configuration.isPressed ? 0.65 : 1)
    }
}
