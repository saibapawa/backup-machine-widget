import AppKit

extension CardState {
    /// Ignores byte counts and progress, which change constantly during a backup.
    var reloadKey: String {
        guard case .ready(let b) = self else { return "\(self)" }
        return "\(b.driveName) \(b.health) \(b.isBackingUp) \(b.frequency?.rawValue ?? "") \(b.lastBackup?.description ?? "")"
    }

    /// Seconds until the next look. In the background, `ChangeWatcher` reports most changes sooner;
    /// a running backup is checked each minute, to notice when it ends.
    func pause(windowOpen: Bool, justChanged: Bool) -> TimeInterval {
        if windowOpen { return 15 }
        if isBackingUp { return 60 }
        if justChanged { return 10 }   // macOS can take a moment to settle after a drive appears
        return 5 * 60
    }

    /// Seconds to gather changes before looking. Time Machine rewrites its settings every few seconds during a backup.
    var settle: TimeInterval { isBackingUp ? 10 : 1 }

    private var isBackingUp: Bool {
        if case .ready(let b) = self { b.isBackingUp } else { false }
    }
}

/// Reports when a drive comes or goes, the Mac wakes, or a settings file is written.
@MainActor final class ChangeWatcher {
    private var observers: [NSObjectProtocol] = []
    private var folder: DispatchSourceFileSystemObject?
    private var seen: Date?

    init(file: URL, onChange: @escaping @MainActor () -> Void) {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didWakeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { onChange() }
            })
        }
        // Settings files are replaced, not edited, so watch the folder and compare the file's date.
        seen = Self.modified(file)
        let descriptor = open(file.deletingLastPathComponent().path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                let date = Self.modified(file)
                guard let self, date != self.seen else { return }
                self.seen = date
                onChange()
            }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        folder = source
    }

    func stop() {
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
        folder?.cancel()
        folder = nil
    }

    private static func modified(_ file: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
    }
}
