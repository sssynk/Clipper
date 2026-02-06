import CoreMedia
import os

nonisolated final class SampleRingBuffer: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let maxAge: TimeInterval

    private struct State: @unchecked Sendable {
        var samples: [CMSampleBuffer] = []
    }

    init(maxAge: TimeInterval = 30.0) {
        self.maxAge = maxAge
    }

    func append(_ sample: CMSampleBuffer) {
        state.withLock { state in
            state.samples.append(sample)
            evict(&state)
        }
    }

    func drain() -> [CMSampleBuffer] {
        state.withLock { state in
            let result = state.samples
            state.samples.removeAll(keepingCapacity: true)
            return result
        }
    }

    func reset() {
        state.withLock { state in
            state.samples.removeAll()
        }
    }

    private func evict(_ state: inout State) {
        guard let last = state.samples.last else { return }
        let cutoff = last.presentationTimeStamp - CMTime(seconds: maxAge, preferredTimescale: 600)
        if let firstValid = state.samples.firstIndex(where: { $0.presentationTimeStamp >= cutoff }) {
            state.samples.removeSubrange(..<firstValid)
        }
    }
}
