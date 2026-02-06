import AVFoundation
import CoreMedia

enum ClipSaver {
    nonisolated static func save(
        videoSamples: [CMSampleBuffer],
        audioSamples: [CMSampleBuffer]
    ) async throws -> URL {
        guard let firstVideo = videoSamples.first else {
            throw ClipError.noVideoSamples
        }

        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Movies/Clipper", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let filename = "Clip \(formatter.string(from: Date())).mp4"
        let url = dir.appendingPathComponent(filename)

        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)

        // Video input — passthrough (already H.264)
        let videoFormatDesc = firstVideo.formatDescription!
        print("[ClipSaver] video format: \(videoFormatDesc)")
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: videoFormatDesc)
        videoInput.expectsMediaDataInRealTime = true
        writer.add(videoInput)

        // Audio input — encode PCM to AAC
        var audioInput: AVAssetWriterInput?
        if let firstAudio = audioSamples.first, let audioFormatDesc = firstAudio.formatDescription {
            let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(audioFormatDesc)?.pointee
            let sampleRate = asbd?.mSampleRate ?? 48000
            let channels = asbd?.mChannelsPerFrame ?? 2
            print("[ClipSaver] audio format: \(sampleRate)Hz, \(channels)ch")

            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVEncoderBitRateKey: 128_000
            ]
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings, sourceFormatHint: audioFormatDesc)
            input.expectsMediaDataInRealTime = true
            writer.add(input)
            audioInput = input
        }

        // Compute time offset so clip starts at t=0
        let timeOffset = firstVideo.presentationTimeStamp
        print("[ClipSaver] timeOffset: \(timeOffset.seconds)s")

        guard writer.startWriting() else {
            print("[ClipSaver] startWriting failed: \(String(describing: writer.error))")
            throw writer.error ?? ClipError.writerFailed
        }
        writer.startSession(atSourceTime: .zero)
        print("[ClipSaver] writer started, writing \(videoSamples.count) video samples...")

        // Write video samples
        var videoWritten = 0
        for sample in videoSamples {
            guard writer.status == .writing else {
                print("[ClipSaver] writer status changed to \(writer.status.rawValue) after \(videoWritten) video samples, error: \(String(describing: writer.error))")
                break
            }
            let adjusted = try Self.offsetSample(sample, by: timeOffset)
            while !videoInput.isReadyForMoreMediaData {
                guard writer.status == .writing else { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            if videoInput.append(adjusted) {
                videoWritten += 1
            } else {
                print("[ClipSaver] video append failed at sample \(videoWritten), writer status: \(writer.status.rawValue), error: \(String(describing: writer.error))")
                break
            }
        }
        videoInput.markAsFinished()
        print("[ClipSaver] video done: \(videoWritten)/\(videoSamples.count) written")

        // Write audio samples
        if let audioInput {
            let relevantAudio = audioSamples.filter { $0.presentationTimeStamp >= timeOffset }
            print("[ClipSaver] writing \(relevantAudio.count) audio samples...")
            var audioWritten = 0
            for sample in relevantAudio {
                guard writer.status == .writing else {
                    print("[ClipSaver] writer status changed to \(writer.status.rawValue) during audio, error: \(String(describing: writer.error))")
                    break
                }
                let adjusted = try Self.offsetSample(sample, by: timeOffset)
                while !audioInput.isReadyForMoreMediaData {
                    guard writer.status == .writing else { break }
                    try await Task.sleep(for: .milliseconds(10))
                }
                if audioInput.append(adjusted) {
                    audioWritten += 1
                } else {
                    print("[ClipSaver] audio append failed at sample \(audioWritten), writer status: \(writer.status.rawValue), error: \(String(describing: writer.error))")
                    break
                }
            }
            audioInput.markAsFinished()
            print("[ClipSaver] audio done: \(audioWritten)/\(relevantAudio.count) written")
        }

        print("[ClipSaver] calling finishWriting...")
        await writer.finishWriting()
        print("[ClipSaver] finishWriting completed, status: \(writer.status.rawValue)")

        if writer.status == .failed {
            throw writer.error ?? ClipError.writerFailed
        }

        return url
    }

    private nonisolated static func offsetSample(_ sample: CMSampleBuffer, by offset: CMTime) throws -> CMSampleBuffer {
        let count = sample.numSamples
        var timingInfo = (0..<count).map { i -> CMSampleTimingInfo in
            var info = CMSampleTimingInfo()
            CMSampleBufferGetSampleTimingInfo(sample, at: i, timingInfoOut: &info)
            info.presentationTimeStamp = info.presentationTimeStamp - offset
            if info.decodeTimeStamp.isValid {
                info.decodeTimeStamp = info.decodeTimeStamp - offset
            }
            return info
        }

        var newSample: CMSampleBuffer?
        let status = CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault,
            sampleBuffer: sample,
            sampleTimingEntryCount: timingInfo.count,
            sampleTimingArray: &timingInfo,
            sampleBufferOut: &newSample
        )

        guard status == noErr, let result = newSample else {
            throw ClipError.timingAdjustFailed
        }

        return result
    }

    enum ClipError: Error, CustomStringConvertible {
        case noVideoSamples
        case writerFailed
        case timingAdjustFailed

        var description: String {
            switch self {
            case .noVideoSamples: "No video samples to save"
            case .writerFailed: "Asset writer failed"
            case .timingAdjustFailed: "Failed to adjust sample timing"
            }
        }
    }
}
