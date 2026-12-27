import CoreGraphics
import Dispatch
import os

/// Decodes the image selected in the picker before the user confirms, so that the change starts at once.
///
/// Only the image of the latest selection is kept. Call it from a single thread.
package final class EarlyDecoder {
    /// Decoding of one image, shared with the thread that does it.
    private final class Job: Sendable {
        /// Progress of the work.
        enum State: Sendable { case waiting, running, cancelled, done(DecodedImage?) }

        let path: String
        /// Version of the file when it was selected: an edited image must be decoded again.
        let version: FileVersion?
        private let state = OSAllocatedUnfairLock(initialState: State.waiting)
        private let finished = DispatchGroup()

        init(_ path: String) {
            self.path = path
            version = FileVersion(of: path)
            finished.enter()
        }

        /// Decode the image, unless another call did or the job was cancelled.
        func run(filling size: CGSize) {
            let isMine = state.withLock { state in
                guard case .waiting = state else { return false }
                state = .running
                return true
            }
            guard isMine else { return }
            let image = try? DecodedImage(path, filling: size)
            state.withLock { $0 = .done(image) }
            finished.leave()
        }

        /// Give up, unless the decoding has started: it cannot be stopped.
        func cancel() {
            let isMine = state.withLock { state in
                guard case .waiting = state else { return false }
                state = .cancelled
                return true
            }
            if isMine { finished.leave() }
        }

        /// Wait for the image.
        func result() -> DecodedImage? {
            finished.wait()
            return state.withLock { if case .done(let image) = $0 { image } else { nil } }
        }
    }

    /// Area to fill, in pixels.
    private let size: CGSize
    /// How long an image must stay selected, so that moving through the grid decodes nothing.
    private let delay: Double
    private var job: Job?
    /// Decodes one image at a time, however fast the selection moves.
    private let queue = DispatchQueue(label: "tenture.early", qos: .userInitiated)

    package init(filling size: CGSize, delay: Double = 0.15) {
        self.size = size
        self.delay = delay
    }

    /// Decode an image if it stays selected. It replaces the previous one. `nil` only forgets that one.
    package func select(_ path: String?) {
        guard path != job?.path else { return }
        job?.cancel()
        job = path.map(Job.init)
        guard let job else { return }
        queue.asyncAfter(deadline: .now() + delay) { [size] in job.run(filling: size) }
    }

    /// Decode the image that the user chose, now if it had not started.
    package func confirm(_ path: String) {
        select(path)
        guard let job else { return }
        // Do not wait for an image that was selected before.
        DispatchQueue.global(qos: .userInitiated).async { [size] in job.run(filling: size) }
    }

    /// Return an image, waiting for the end of its decoding, or `nil` when it is not the selected one, was edited,
    /// cannot be read or is too small for this area: a larger display can be connected during the choice.
    package func image(_ path: String, filling area: CGSize) -> DecodedImage? {
        guard area.width <= size.width, area.height <= size.height, let job, job.path == path, job.version != nil, job.version == FileVersion(of: path) else { return nil }
        job.run(filling: size)
        return job.result()
    }
}
