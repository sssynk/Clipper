import SwiftUI

@main
struct ClipperApp: App {
    @State private var recorder = ScreenRecorder()
    @State private var hotkeyManager = HotkeyManager()

    var body: some Scene {
        MenuBarExtra("Clipper", systemImage: "record.circle") {
            MenuBarView(recorder: recorder)
                .onAppear {
                    hotkeyManager.onHotkey = { [recorder] in
                        recorder.saveClip()
                    }
                    Task {
                        await recorder.refreshDisplays()
                    }
                }
        }
    }
}
