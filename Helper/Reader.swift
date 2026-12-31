import Foundation

/// Reads Time Machine through Apple's own tools. None of this needs root or Full Disk Access.
enum Reader {
    static let preferences = "/Library/Preferences/com.apple.TimeMachine"

    static func state() -> CardState? {
        guard let prefs = plist("/usr/bin/defaults", ["export", preferences, "-"]) else { return nil }
        let info = plist("/usr/bin/tmutil", ["destinationinfo", "-X"])
        let configured = info?["Destinations"] as? [[String: Any]] ?? []
        let lastID = prefs["LastDestinationID"] as? String
        guard let destination = configured.first(where: { $0["ID"] as? String == lastID }) ?? configured.first else {
            return .noDisk
        }
        let id = destination["ID"] as? String
        let saved = (prefs["Destinations"] as? [[String: Any]])?.first { $0["DestinationID"] as? String == id }

        var state = BackupState(driveName: destination["Name"] as? String ?? "Backup disk", health: .disconnected)
        state.frequency = frequency(prefs)
        state.lastBackup = (saved?["SnapshotDates"] as? [Date])?.max()

        if let mount = destination["MountPoint"] as? String {
            state.health = HealthMonitor.health(destination: id ?? mount, mount: mount)
            let url = URL(fileURLWithPath: mount)
            let space = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeTotalCapacityKey])
            state.freeBytes = space?.volumeAvailableCapacity.map(Int64.init)
            state.totalBytes = space?.volumeTotalCapacity.map(Int64.init)
        } else if let free = (saved?["BytesAvailable"] as? NSNumber)?.int64Value,
                  let used = (saved?["BytesUsed"] as? NSNumber)?.int64Value {
            state.freeBytes = free
            state.totalBytes = free + used
        }

        if let status = plist("/usr/bin/tmutil", ["status", "-X"]), number(status["Running"]) == 1 {
            state.isBackingUp = true
            let percent = number((status["Progress"] as? [String: Any])?["Percent"])
            state.progress = percent.flatMap { (0...1).contains($0) ? $0 : nil }
        }
        return .ready(state)
    }

    static func smartStatus(_ mount: String) -> String? {
        plist("/usr/sbin/diskutil", ["info", "-plist", mount], limit: 60)?["SMARTStatus"] as? String
    }

    static func currentFrequency() -> Frequency? {
        plist("/usr/bin/defaults", ["export", preferences, "-"]).flatMap(frequency)
    }

    private static func frequency(_ prefs: [String: Any]) -> Frequency? {
        Frequency(automatic: number(prefs["AutoBackup"]) == 1, interval: number(prefs["AutoBackupInterval"]).map(Int.init))
    }

    /// tmutil writes some numbers as strings.
    private static func number(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap(Double.init)
    }

    private static func plist(_ tool: String, _ arguments: [String], limit: TimeInterval = 8) -> [String: Any]? {
        guard let data = try? run(tool, arguments, limit: limit) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    @discardableResult
    static func run(_ tool: String, _ arguments: [String], limit: TimeInterval = 8) throws -> Data {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        // A stuck tool must not freeze the helper.
        let stop = DispatchWorkItem { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
        DispatchQueue.global().asyncAfter(deadline: .now() + limit, execute: stop)
        defer { stop.cancel() }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw HelperError("\(tool) failed") }
        return data
    }
}
