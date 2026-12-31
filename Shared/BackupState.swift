import Foundation

enum Frequency: String, CaseIterable, Codable {
    case manual, hourly, daily, weekly

    var interval: Int? {
        switch self {
        case .manual: nil
        case .hourly: 3600
        case .daily: 86400
        case .weekly: 604800
        }
    }

    var title: String { rawValue.capitalized }
    var shortTitle: String {
        switch self {
        case .manual: "Off"
        case .hourly: "1h"
        case .daily: "1d"
        case .weekly: "1w"
        }
    }
    var spoken: String {
        self == .manual ? "Back up manually" : "Back up \(rawValue)"
    }

    /// Nil when another tool has set an interval System Settings doesn't offer.
    init?(automatic: Bool, interval: Int?) {
        guard automatic else { self = .manual; return }
        let seconds = interval ?? 3600
        guard let match = Self.allCases.first(where: { $0.interval == seconds }) else { return nil }
        self = match
    }
}

struct BackupState: Codable, Equatable {
    enum Health: String, Codable { case healthy, failing, unreported, disconnected }

    var driveName: String
    var health: Health
    var freeBytes: Int64?
    var totalBytes: Int64?
    var isBackingUp = false
    var progress: Double?
    var lastBackup: Date?
    var frequency: Frequency?

    var usedFraction: Double? {
        guard let freeBytes, let totalBytes, totalBytes > 0 else { return nil }
        return min(1, max(0, 1 - Double(freeBytes) / Double(totalBytes)))
    }

    static let sample = BackupState(driveName: "Backup Drive", health: .healthy,
                                    freeBytes: 640_000_000_000, totalBytes: 1_000_000_000_000,
                                    lastBackup: .now.addingTimeInterval(-1500), frequency: .hourly)
}

/// What the card can show. `noDisk` and `needsSetup` are states of their own, not a blank card.
enum CardState: Codable, Equatable {
    case ready(BackupState)
    case noDisk
    case needsSetup
}
