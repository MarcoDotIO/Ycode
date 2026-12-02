#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation
import YcodeSubprocess

/// One simctl request with a time limit, as the live picture runs it.
public struct SimctlTimedResult: Equatable, Sendable {
    public var status: Int32
    /// Standard output and standard error together.
    public var output: String
    /// The request passed its time limit and Ycode stopped its own simctl
    /// process (by its exact PID).
    public var timedOut: Bool
    /// The simctl process's PID (0: it did not start).
    public var pid: Int32

    public init(status: Int32, output: String, timedOut: Bool = false, pid: Int32 = 0) {
        self.status = status
        self.output = output
        self.timedOut = timedOut
        self.pid = pid
    }
}

/// How the live picture of a Mac simulator runs simctl
/// (`specs/ide/device-hub.md` §I.19 rules 2 and 3): the simctl binary's path
/// is resolved once (`xcrun -f simctl`) and the binary is then called
/// directly, which saves `xcrun`'s lookup on every picture; each request has
/// a time limit, after which Ycode kills its own simctl process by PID.
///
/// Both steps are injected, so tests run a fake simctl that writes pictures
/// they make themselves; nothing boots or captures an Apple simulator.
public struct SimctlLiveRunner: Sendable {
    /// Finds the simctl binary (`xcrun -f simctl`); nil when it cannot.
    public var resolve: @Sendable () -> String?
    /// Runs the binary at `path` with `arguments`, stopped after `timeout` seconds.
    public var run: @Sendable (_ path: String, _ arguments: [String], _ timeout: TimeInterval) -> SimctlTimedResult
    private let resolved = ResolvedPath()

    public init(resolve: @escaping @Sendable () -> String?,
                run: @escaping @Sendable (_ path: String, _ arguments: [String], _ timeout: TimeInterval) -> SimctlTimedResult) {
        self.resolve = resolve
        self.run = run
    }

    /// simctl's path, resolved on first use and kept (a failed lookup is
    /// asked again next time).
    public func simctlPath() -> String? { resolved.value(resolve) }

    /// This Mac's simctl, through `xcrun -f simctl`.
    public static let thisMac = SimctlLiveRunner(resolve: SimctlLiveRunner.xcrunFind, run: SimctlLiveRunner.timedProcess)

    /// `xcrun -f simctl`, the binary's absolute path (nil: no simctl).
    public static let xcrunFind: @Sendable () -> String? = {
        let r = SimctlLiveRunner.timedProcess("/usr/bin/xcrun", ["-f", "simctl"], 30)
        guard r.status == 0, !r.timedOut else { return nil }
        let path = r.output.split(whereSeparator: \.isNewline).last.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        return path.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: path) ? path : nil
    }

    /// Runs a program with its output in a private file (as `Simctl.xcrun`:
    /// processes simctl starts may hold a pipe open), waiting at most
    /// `timeout` seconds. Past it, the program is killed by its own PID and
    /// the result says so.
    public static let timedProcess: @Sendable (String, [String], TimeInterval) -> SimctlTimedResult = { path, args, timeout in
        MainThreadGuard.blockingCall("simctl \(args.first ?? "")")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("ycode-simctl-live-\(UUID().uuidString).txt")
        FileManager.default.createFile(atPath: file.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let h = try? FileHandle(forWritingTo: file) else { return SimctlTimedResult(status: 127, output: "no temporary file") }
        p.standardOutput = h
        p.standardError = h
        let ended = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in ended.signal() }
        guard (try? p.runWithSignalsUnblocked()) != nil else {
            try? h.close()
            return SimctlTimedResult(status: 127, output: "\(path) not found")
        }
        let pid = p.processIdentifier
        var timedOut = false
        if ended.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            // Only this request's own process, by its exact PID, and only
            // while it has not ended.
            if p.isRunning { kill(pid, SIGKILL) }
            ended.wait()
        }
        try? h.close()
        let output = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        return SimctlTimedResult(status: timedOut ? -1 : p.terminationStatus, output: output, timedOut: timedOut, pid: pid)
    }
}

/// The resolved simctl path, shared by every copy of a runner.
private final class ResolvedPath: @unchecked Sendable {
    private let lock = NSLock()
    private var path: String?

    func value(_ resolve: () -> String?) -> String? {
        lock.lock()
        defer { lock.unlock() }
        if let path { return path }
        path = resolve()
        return path
    }
}
