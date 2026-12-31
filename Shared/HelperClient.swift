import Foundation

/// One executable, two launchd jobs: a per-user agent that reads, and a root daemon that only sets the schedule.
@objc protocol HelperProtocol {
    func readState(reply: @escaping (Data?) -> Void)
    /// Replies with nil on success, otherwise a message to show.
    func setFrequency(_ rawValue: String, reply: @escaping (String?) -> Void)
    /// Whether macOS will let the helper change the schedule, which takes Full Disk Access as well as root.
    func canWriteSchedule(reply: @escaping (Bool) -> Void)
}

enum HelperID {
    static let statusService = "\(teamID).backupmachinewidget.status"
    static let scheduleService = "\(teamID).backupmachinewidget.schedule"
    /// Signed by the team that built this copy, and not a debug build: those can be taken over by other programs.
    private static let team = "anchor apple generic and certificate leaf[subject.OU] = \"\(teamID)\""
        + " and !(entitlement[\"com.apple.security.get-task-allow\"] exists)"
    static let clientRequirement = team
        + " and (identifier \"local.backupmachinewidget\" or identifier \"local.backupmachinewidget.widget\")"
    static let helperRequirement = team + " and identifier \"local.backupmachinewidget.helper\""
}

struct HelperError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum HelperClient {
    static func state() async -> CardState {
        guard let data = try? await call(HelperID.statusService, { proxy, done in proxy.readState { done($0) } }),
              let state = try? JSONDecoder().decode(CardState.self, from: data) else { return .needsSetup }
        return state
    }

    enum Access { case ready, needsFullDiskAccess, unavailable }

    static func scheduleAccess() async -> Access {
        let allowed: Bool? = try? await call(HelperID.scheduleService, timeout: 3) { proxy, done in
            proxy.canWriteSchedule { done($0) }
        }
        return switch allowed {
        case true?: .ready
        case false?: .needsFullDiskAccess
        case nil: .unavailable
        }
    }

    static func setFrequency(_ frequency: Frequency) async throws {
        let message: String? = try await call(HelperID.scheduleService) { proxy, done in
            proxy.setFrequency(frequency.rawValue) { done(.some($0)) }
        }
        if let message { throw HelperError(message) }
    }

    /// Resumes exactly once: on the reply, on a connection error, or at the timeout.
    private static func call<T>(_ service: String, timeout: TimeInterval = 10,
                                _ body: @escaping (HelperProtocol, @escaping (T?) -> Void) -> Void) async throws -> T {
        let connection = NSXPCConnection(machServiceName: service,
                                         options: service == HelperID.scheduleService ? .privileged : [])
        connection.remoteObjectInterface = NSXPCInterface(with: HelperProtocol.self)
        connection.setCodeSigningRequirement(HelperID.helperRequirement)
        defer { connection.invalidate() }
        return try await withCheckedThrowingContinuation { continuation in
            let once = Once()
            let finish: (Result<T, Error>) -> Void = { result in
                if once.claim() { continuation.resume(with: result) }
            }
            connection.invalidationHandler = { finish(.failure(HelperError("The helper isn't available."))) }
            connection.interruptionHandler = { finish(.failure(HelperError("The helper stopped unexpectedly."))) }
            connection.resume()
            let proxy = connection.remoteObjectProxyWithErrorHandler { finish(.failure($0)) }
            guard let helper = proxy as? HelperProtocol else {
                return finish(.failure(HelperError("The helper isn't available.")))
            }
            body(helper) { value in
                finish(value.map(Result.success) ?? .failure(HelperError("The helper sent no data.")))
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                finish(.failure(HelperError("The helper didn't answer.")))
            }
        }
    }
}

private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if claimed { return false }
        claimed = true
        return true
    }
}
