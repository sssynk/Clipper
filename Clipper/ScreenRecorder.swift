import ScreenCaptureKit
import AVFoundation
import Observation

@Observable
@MainActor
final class ScreenRecorder {
    var isRecording = false
    var isSaving = false
    var lastSavedURL: URL?
    var errorMessage: String?
    var availableDisplays: [SCDisplay] = []
    var selectedDisplay: SCDisplay?

    private var stream: SCStream?
    private var streamOutput: StreamOutput?
    private var encoder: VideoEncoder?
    private let videoBuffer = SampleRingBuffer()
    private let audioBuffer = SampleRingBuffer()

    func refreshDisplays() async {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            availableDisplays = content.displays
            if selectedDisplay == nil {
                selectedDisplay = content.displays.first
            }
        } catch {
            errorMessage = "Failed to get displays: \(error.localizedDescription)"
        }
    }

    func selectDisplay(_ display: SCDisplay) {
        selectedDisplay = display
        if isRecording {
            Task {
                stopRecording()
                try? await Task.sleep(for: .milliseconds(100))
                await startRecording()
            }
        }
    }

    func startRecording() async {
        guard let display = selectedDisplay else {
            errorMessage = "No display selected"
            return
        }

        errorMessage = nil
        videoBuffer.reset()
        audioBuffer.reset()

        let width = display.width
        let height = display.height

        let enc = VideoEncoder(width: Int32(width), height: Int32(height))
        enc.onEncodedSample = { [videoBuffer] sample in
            videoBuffer.append(sample)
        }
        encoder = enc

        let config = SCStreamConfiguration()
        config.width = width
        config.height = height
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.queueDepth = 6
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true

        let filter = SCContentFilter(display: display, excludingWindows: [])

        let output = StreamOutput(
            onVideo: { [enc] sampleBuffer in
                guard let pixelBuffer = sampleBuffer.imageBuffer else { return }
                let pts = sampleBuffer.presentationTimeStamp
                let dur = sampleBuffer.duration
                enc.encode(pixelBuffer: pixelBuffer, pts: pts, duration: dur)
            },
            onAudio: { [audioBuffer] sampleBuffer in
                audioBuffer.append(sampleBuffer)
            }
        )
        streamOutput = output

        do {
            let scStream = SCStream(filter: filter, configuration: config, delegate: nil)
            try scStream.addStreamOutput(output, type: .screen, sampleHandlerQueue: .global(qos: .userInteractive))
            try scStream.addStreamOutput(output, type: .audio, sampleHandlerQueue: .global(qos: .userInteractive))
            try await scStream.startCapture()
            stream = scStream
            isRecording = true
        } catch {
            errorMessage = "Failed to start capture: \(error.localizedDescription)"
            encoder?.invalidate()
            encoder = nil
        }
    }

    func stopRecording() {
        guard let stream else { return }
        Task {
            try? await stream.stopCapture()
        }
        self.stream = nil
        encoder?.invalidate()
        encoder = nil
        streamOutput = nil
        isRecording = false
    }

    func saveClip() {
        guard isRecording else {
            errorMessage = "Not recording"
            return
        }
        guard !isSaving else { return }

        let videoSamples = videoBuffer.drain()
        let audioSamples = audioBuffer.drain()

        print("[Clipper] saveClip: \(videoSamples.count) video, \(audioSamples.count) audio samples")

        guard !videoSamples.isEmpty else {
            errorMessage = "No video captured yet — wait a few seconds"
            return
        }

        isSaving = true
        errorMessage = nil

        Task.detached { [weak self] in
            do {
                let url = try await ClipSaver.save(videoSamples: videoSamples, audioSamples: audioSamples)
                await MainActor.run {
                    self?.lastSavedURL = url
                    self?.isSaving = false
                }
            } catch {
                await MainActor.run {
                    self?.errorMessage = "Save failed: \(error)"
                    self?.isSaving = false
                }
            }
        }
    }
}

// MARK: - StreamOutput

private final class StreamOutput: NSObject, SCStreamOutput, @unchecked Sendable {
    let onVideo: @Sendable (CMSampleBuffer) -> Void
    let onAudio: @Sendable (CMSampleBuffer) -> Void

    init(onVideo: @escaping @Sendable (CMSampleBuffer) -> Void,
         onAudio: @escaping @Sendable (CMSampleBuffer) -> Void) {
        self.onVideo = onVideo
        self.onAudio = onAudio
    }

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sampleBuffer.isValid else { return }
        switch type {
        case .screen:
            onVideo(sampleBuffer)
        case .audio:
            onAudio(sampleBuffer)
        @unknown default:
            break
        }
    }
}
