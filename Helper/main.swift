import Foundation
import OSLog

private let log = Logger(subsystem: "local.backupmachinewidget", category: "helper")
private let isRoot = geteuid() == 0
private let launched = Date()
private let installed = InstalledCopy.current()

final class Helper: NSObject, HelperProtocol, NSXPCListenerDelegate {
    private let queue = DispatchQueue(label: "local.backupmachinewidget.helper")
    private var lastUse = Date()

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: HelperProtocol.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func canWriteSchedule(reply: @escaping (Bool) -> Void) {
        queue.async {
            // Opening the protected file is the direct test for Full Disk Access.
            let file = open(Reader.preferences + ".plist", O_RDONLY)
            let allowed = isRoot && file >= 0
            if file >= 0 { close(file) }
            reply(allowed)
            self.touch()
            // Start fresh in case a later grant needs it, but not before launchd's 10-second minimum:
            // quitting sooner makes launchd hold back the next launch, and callers time out.
            if !allowed { self.queue.asyncAfter(deadline: .now() + max(0.5, 11 - Date().timeIntervalSince(launched))) { exit(0) } }
        }
    }

    func readState(reply: @escaping (Data?) -> Void) {
        queue.async {
            // The root copy only sets the schedule; the per-user copy does the reading.
            guard !isRoot else { self.touch(); return reply(nil) }
            reply(Reader.state().flatMap { try? JSONEncoder().encode($0) })
            self.touch()
        }
    }

    func setFrequency(_ rawValue: String, reply: @escaping (String?) -> Void) {
        queue.async {
            defer { self.touch() }
            // Only these four fixed values ever reach a command line.
            guard isRoot, let frequency = Frequency(rawValue: rawValue) else { return reply("That schedule isn't supported.") }
            do {
                if let interval = frequency.interval {
                    try Reader.run("/usr/bin/defaults", ["write", Reader.preferences, "AutoBackupInterval", "-int", "\(interval)"])
                }
                try Reader.run("/usr/bin/defaults", ["write", Reader.preferences, "AutoBackup", "-bool", frequency == .manual ? "NO" : "YES"])
            } catch {
                log.error("write failed: \(error, privacy: .public)")
            }
            // Trust what macOS reports back, not the exit code.
            let actual = Reader.currentFrequency()
            log.notice("asked \(rawValue, privacy: .public), now \(actual?.rawValue ?? "custom", privacy: .public)")
            reply(actual == frequency ? nil : "macOS didn't accept the change. Set it in Time Machine settings.")
        }
    }

    /// launchd starts the helper on demand, so it has no reason to linger.
    func touch() {
        lastUse = Date()
        if installed.isOutdated {   // let the reply go out first
            queue.asyncAfter(deadline: .now() + 0.5) { exit(0) }
            return
        }
        queue.asyncAfter(deadline: .now() + 20) {
            if Date().timeIntervalSince(self.lastUse) >= 19.5 { exit(0) }
        }
    }
}

if CommandLine.arguments.contains("--print") {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .prettyPrinted
    print(String(decoding: try encoder.encode(Reader.state()), as: UTF8.self))
    exit(0)
}

let helper = Helper()
let listener = NSXPCListener(machServiceName: isRoot ? HelperID.scheduleService : HelperID.statusService)
listener.setConnectionCodeSigningRequirement(HelperID.clientRequirement)
listener.delegate = helper
listener.resume()
helper.touch()
dispatchMain()
