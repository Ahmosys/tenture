import Foundation
import Testing
@testable import TentureCore

struct ChangeQueueTests {
    // flock belongs to the open file, so threads compete like processes do.
    @Test(.timeLimit(.minutes(1))) func `only the latest waiting request runs`() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let ticket = directory.appendingPathComponent("latest-request")

        func request() -> Task<Bool, any Error> {
            Task { @concurrent in try ChangeQueue.withLatestRequest(in: directory) { true } ?? false }
        }
        func waitForNewTicket(after old: Data?) async throws {
            while try Data(contentsOf: ticket) == old { try await Task.sleep(for: .milliseconds(5)) }
        }

        let release = DispatchSemaphore(value: 0)
        let (entered, signal) = AsyncStream.makeStream(of: Void.self)
        Thread.detachNewThread {
            _ = try? ChangeQueue.withLatestRequest(in: directory) {
                signal.finish()
                release.wait()
            }
        }
        for await _ in entered {}
        let first = try Data(contentsOf: ticket)
        let older = request()
        try await waitForNewTicket(after: first)
        let second = try Data(contentsOf: ticket)
        let newest = request()
        try await waitForNewTicket(after: second)
        release.signal()
        #expect(try await older.value == false)
        #expect(try await newest.value == true)
    }

    @Test func `an error releases the lock`() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(throws: TentureError.noDisplay) {
            try ChangeQueue.withLatestRequest(in: directory) { throw TentureError.noDisplay }
        }
        #expect(try ChangeQueue.withLatestRequest(in: directory) { 1 } == 1)
    }
}
