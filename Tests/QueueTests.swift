import Foundation

@main struct QueueTests {
    static func main() throws {
        if CommandLine.arguments.count == 2 {
            let queue = try ChangeQueue(directory: URL(fileURLWithPath: CommandLine.arguments[1]))
            let acquired = try queue.acquire()
            exit(acquired ? 0 : 2)
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var active: ChangeQueue? = try ChangeQueue(directory: directory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let acquired = try active!.acquire()
        precondition(acquired)
        let ticket = directory.appendingPathComponent("latest-request")
        func start() throws -> Process {
            let before = try Data(contentsOf: ticket)
            let child = Process()
            child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
            child.arguments = [directory.path]
            try child.run()
            for _ in 0..<500 {
                if try Data(contentsOf: ticket) != before { return child }
                usleep(10000)
            }
            fatalError("No waiting request")
        }
        let older = try start()
        let newest = try start()
        withExtendedLifetime(active) { precondition(newest.isRunning) }
        active = nil
        older.waitUntilExit()
        newest.waitUntilExit()
        precondition(older.terminationStatus == 2 && newest.terminationStatus == 0)
        print("Latest waiting request wins")
    }
}
