import Security
import XCTest

final class FrequencyTests: XCTestCase {
    func testEveryScheduleSurvivesARoundTrip() {
        for frequency in Frequency.allCases {
            XCTAssertEqual(Frequency(automatic: frequency != .manual, interval: frequency.interval), frequency)
        }
    }

    func testMissingIntervalMeansHourlyAndUnknownOnesAreNotGuessed() {
        XCTAssertEqual(Frequency(automatic: true, interval: nil), .hourly)
        XCTAssertNil(Frequency(automatic: true, interval: 1234))
        XCTAssertEqual(Frequency(automatic: false, interval: 1234), .manual)
    }

    /// The root helper turns names into schedules with this, so nothing else may get through.
    func testOnlyTheFourNamesAreAccepted() {
        XCTAssertEqual(Set(Frequency.allCases.map(\.rawValue)), ["manual", "hourly", "daily", "weekly"])
        for name in ["", "Hourly", "hourly ", "3600", "hourly; reboot", "-int 1"] { XCTAssertNil(Frequency(rawValue: name)) }
    }
}

final class CallerCheckTests: XCTestCase {
    func testRulesNameTheTeamAndRefuseDebugBuilds() throws {
        for rule in [HelperID.clientRequirement, HelperID.helperRequirement] {
            var parsed: SecRequirement?
            XCTAssertEqual(SecRequirementCreateWithString(rule as CFString, [], &parsed), errSecSuccess)
            XCTAssertTrue(rule.contains("anchor apple generic"))
            XCTAssertTrue(rule.contains("certificate leaf[subject.OU] = \"\(teamID)\""))
            XCTAssertTrue(rule.contains("!(entitlement[\"com.apple.security.get-task-allow\"] exists)"))
        }
    }

    /// Connects to a private listener from this test program, which isn't the app.
    func testOtherProgramsAreRefused() {
        XCTAssertEqual(call(rule: nil), "answered")
        XCTAssertEqual(call(rule: HelperID.clientRequirement), "refused")
    }

    private func call(rule: String?) -> String {
        let service = FakeHelper(), listener = NSXPCListener.anonymous()
        listener.delegate = service
        if let rule { listener.setConnectionCodeSigningRequirement(rule) }
        listener.resume()
        let connection = NSXPCConnection(listenerEndpoint: listener.endpoint)
        connection.remoteObjectInterface = NSXPCInterface(with: HelperProtocol.self)
        connection.resume()
        defer { connection.invalidate(); listener.invalidate() }
        let done = expectation(description: "reply")
        done.assertForOverFulfill = false
        var result = "no answer"
        let proxy = connection.remoteObjectProxyWithErrorHandler { _ in result = "refused"; done.fulfill() } as? HelperProtocol
        proxy?.canWriteSchedule { _ in result = "answered"; done.fulfill() }
        wait(for: [done], timeout: 10)
        return withExtendedLifetime(service) { result }
    }
}

private final class FakeHelper: NSObject, NSXPCListenerDelegate, HelperProtocol {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: HelperProtocol.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }
    func readState(reply: @escaping (Data?) -> Void) { reply(nil) }
    func setFrequency(_ rawValue: String, reply: @escaping (String?) -> Void) { reply(nil) }
    func canWriteSchedule(reply: @escaping (Bool) -> Void) { reply(true) }
}

final class InstalledCopyTests: XCTestCase {
    func testNoticesAnUpdateOrRemoval() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("old".utf8).write(to: file)
        let copy = InstalledCopy(path: file.path)
        XCTAssertFalse(copy.isOutdated)
        try Data("new".utf8).write(to: file, options: .atomic)
        XCTAssertTrue(copy.isOutdated)
        let updated = InstalledCopy(path: file.path)
        try FileManager.default.removeItem(at: file)
        XCTAssertTrue(updated.isOutdated)
        XCTAssertFalse(InstalledCopy.current().isOutdated)
    }
}

final class ReaderTests: XCTestCase {
    func testAStuckToolIsStopped() {
        let start = Date()
        XCTAssertThrowsError(try Reader.run("/bin/sleep", ["30"], limit: 1))
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    func testArgumentsNeverReachAShell() throws {
        let output = try Reader.run("/bin/echo", ["$(whoami); `id`"])
        XCTAssertEqual(String(decoding: output, as: UTF8.self), "$(whoami); `id`\n")
    }
}
