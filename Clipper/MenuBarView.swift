import SwiftUI
import ScreenCaptureKit

struct MenuBarView: View {
    @Bindable var recorder: ScreenRecorder

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Status
            HStack(spacing: 6) {
                Circle()
                    .fill(recorder.isRecording ? .red : .secondary)
                    .frame(width: 8, height: 8)
                Text(recorder.isRecording ? "Recording" : "Idle")
                    .font(.headline)
            }
            .padding(.horizontal)
            .padding(.top, 8)

            Divider()

            // Display picker
            if recorder.availableDisplays.count > 1 {
                Menu("Display") {
                    ForEach(recorder.availableDisplays, id: \.displayID) { display in
                        Button {
                            recorder.selectDisplay(display)
                        } label: {
                            HStack {
                                Text("Display \(display.displayID)")
                                if display.displayID == recorder.selectedDisplay?.displayID {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal)
            }

            // Start / Stop
            Button {
                if recorder.isRecording {
                    recorder.stopRecording()
                } else {
                    Task { await recorder.startRecording() }
                }
            } label: {
                Label(
                    recorder.isRecording ? "Stop Recording" : "Start Recording",
                    systemImage: recorder.isRecording ? "stop.circle" : "record.circle"
                )
            }
            .padding(.horizontal)

            // Save Clip
            Button {
                recorder.saveClip()
            } label: {
                Label("Save Clip (Cmd+Shift+X)", systemImage: "scissors")
            }
            .disabled(!recorder.isRecording || recorder.isSaving)
            .padding(.horizontal)

            if recorder.isSaving {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Saving...")
                        .font(.caption)
                }
                .padding(.horizontal)
            }

            // Error
            if let error = recorder.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal)
            }

            // Show in Finder
            if let url = recorder.lastSavedURL {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } label: {
                    Label("Show in Finder", systemImage: "folder")
                }
                .padding(.horizontal)
            }

            Divider()

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
        .frame(width: 240)
    }
}
