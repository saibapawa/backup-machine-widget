import Foundation

/// Reads SMART status sparingly. USB adapters refuse or stall SMART requests during heavy writes, such as
/// a backup, and diskutil reports that as "Not Supported". So: ask rarely, remember the last real answer,
/// and never hold up the rest of the card for long.
enum HealthMonitor {
    private static let recheck: TimeInterval = 30 * 60
    private static let trust: TimeInterval = 7 * 24 * 3600
    private static let patience: TimeInterval = 3

    private static let store = UserDefaults(suiteName: "local.backupmachinewidget.health")
    private static let lock = NSLock()
    private static var running: DispatchGroup?

    static func health(destination id: String, mount: String) -> BackupState.Health {
        if let known = remembered(id, within: recheck) { return known }
        _ = check(id, mount).wait(timeout: .now() + patience)
        return remembered(id, within: trust) ?? .unreported
    }

    /// Joins a check already under way instead of sending the drive a second one.
    private static func check(_ id: String, _ mount: String) -> DispatchGroup {
        lock.lock(); defer { lock.unlock() }
        if let running { return running }
        let group = DispatchGroup()
        running = group
        group.enter()
        DispatchQueue.global().async {
            let answer: BackupState.Health? = switch Reader.smartStatus(mount) {
            case "Verified": .healthy
            case "Failing": .failing
            default: nil
            }
            if let answer { store?.set(["health": answer.rawValue, "date": Date()], forKey: id) }
            lock.lock(); running = nil; lock.unlock()
            group.leave()
        }
        return group
    }

    private static func remembered(_ id: String, within age: TimeInterval) -> BackupState.Health? {
        guard let entry = store?.dictionary(forKey: id), let date = entry["date"] as? Date,
              Date().timeIntervalSince(date) < age else { return nil }
        return (entry["health"] as? String).flatMap(BackupState.Health.init)
    }
}
