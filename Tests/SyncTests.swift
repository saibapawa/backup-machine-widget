import XCTest

final class SyncTests: XCTestCase {
    private var backup = BackupState(driveName: "Backup Drive", health: .healthy, freeBytes: 10, totalBytes: 100, frequency: .daily)

    func testOnlyRealChangesReloadTheWidget() {
        let before = CardState.ready(backup).reloadKey
        backup.freeBytes = 5
        backup.progress = 0.4
        XCTAssertEqual(CardState.ready(backup).reloadKey, before)
        let changes: [(inout BackupState) -> Void] = [
            { $0.driveName = "New Drive" }, { $0.health = .disconnected }, { $0.isBackingUp = true },
            { $0.frequency = .hourly }, { $0.lastBackup = .now },
        ]
        for change in changes {
            var copy = backup
            change(&copy)
            XCTAssertNotEqual(CardState.ready(copy).reloadKey, before)
        }
        XCTAssertNotEqual(CardState.noDisk.reloadKey, CardState.needsSetup.reloadKey)
    }

    func testLooksLessOftenInTheBackground() {
        XCTAssertEqual(CardState.ready(backup).pause(windowOpen: true, justChanged: false), 15)
        XCTAssertEqual(CardState.ready(backup).pause(windowOpen: false, justChanged: true), 10)
        XCTAssertEqual(CardState.ready(backup).pause(windowOpen: false, justChanged: false), 300)
        backup.isBackingUp = true
        XCTAssertEqual(CardState.ready(backup).pause(windowOpen: false, justChanged: true), 60)
        XCTAssertGreaterThan(CardState.ready(backup).settle, CardState.noDisk.settle)
    }

    @MainActor func testNoticesOnlyItsOwnFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("settings.plist")
        try Data("one".utf8).write(to: file)

        var reports = 0
        let watcher = ChangeWatcher(file: file) { reports += 1 }
        defer { watcher.stop() }
        try Data("x".utf8).write(to: folder.appendingPathComponent("other.plist"), options: .atomic)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(reports, 0)
        try Data("two".utf8).write(to: file, options: .atomic)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertGreaterThan(reports, 0)
    }
}
