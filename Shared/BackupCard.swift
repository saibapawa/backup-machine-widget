import SwiftUI
import WidgetKit

enum Palette {
    static let healthy = Color(red: 0.043, green: 0.369, blue: 0.345)   // Time Machine teal, deepened for white text, #0B5E58
    static let failing = Color(red: 0.608, green: 0.173, blue: 0.122)   // #9B2C1F
    static let idle = Color(red: 0.349, green: 0.329, blue: 0.302)      // warm stone, shared with Tailscale Switch, #59544D
    static let secondary = Color.white.opacity(0.82)

    /// The card's colour is the drive's health.
    static func card(_ state: CardState) -> Color {
        guard case .ready(let backup) = state else { return idle }
        return switch backup.health {
        case .healthy: healthy
        case .failing: failing
        case .unreported, .disconnected: idle
        }
    }
}

/// `segment` wraps each frequency in whatever can act on it: an intent toggle, a link, or a button.
struct BackupCard<Segment: View>: View {
    let state: CardState
    let compact: Bool
    @ViewBuilder let segment: (Frequency) -> Segment

    var body: some View {
        Group {
            switch state {
            case .ready(let backup): ready(backup)
            case .noDisk: message("No backup disk", "Click to choose one in Time Machine settings.")
            case .needsSetup: message("Backup Machine", "Click to finish setup.")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(.white)
    }

    private func message(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            DriveMark(size: compact ? 30 : 34)
            Spacer(minLength: 0)
            Text(title).font(.system(size: compact ? 15 : 17, weight: .semibold))
            Text(detail).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func ready(_ backup: BackupState) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if compact {
                HealthLabel(health: backup.health, compact: true)
            } else {
                HStack(spacing: 10) {
                    DriveMark(size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(backup.driveName).font(.system(size: 15, weight: .semibold))
                        HealthLabel(health: backup.health, compact: false)
                    }
                }
                .lineLimit(1)
            }
            Spacer(minLength: 4)
            SpaceGauge(backup: backup, compact: compact)
            Spacer(minLength: 4)
            if !compact {
                WeekRuler(frequency: backup.frequency).padding(.bottom, 5)
            }
            FrequencyControl(selection: backup.frequency, compact: compact, segment: segment)
        }
    }
}

struct DriveMark: View {
    let size: CGFloat
    var body: some View {
        Image(systemName: "externaldrive.fill.badge.timemachine")
            .resizable()
            .scaledToFit()
            .frame(width: size)
            .accessibilityHidden(true)
    }
}

struct HealthLabel: View {
    let health: BackupState.Health
    let compact: Bool

    private var words: (icon: String, text: String) {
        switch health {
        case .healthy: ("checkmark.circle.fill", "Drive healthy")
        case .failing: ("exclamationmark.triangle.fill", compact ? "Drive failing" : "Drive failing, replace it soon")
        case .unreported: ("questionmark.circle.fill", compact ? "Health unknown" : "Drive health not available")
        case .disconnected: ("minus.circle.fill", compact ? "Not connected" : "Not connected, last known space")
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: words.icon).accessibilityHidden(true)
            Text(words.text)
        }
        .font(.system(size: 13, weight: compact ? .semibold : .medium))
        .foregroundStyle(compact || health == .failing ? .white : Palette.secondary)
        .lineLimit(1)
    }
}

struct SpaceGauge: View {
    let backup: BackupState
    let compact: Bool

    private var activity: String {
        if backup.isBackingUp { return "Backing up" }
        guard let last = backup.lastBackup else { return "No backups yet" }
        return "Backed up " + last.formatted(.relative(presentation: .named))
    }

    private func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let free = backup.freeBytes, let total = backup.totalBytes, let used = backup.usedFraction {
                if compact {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(size(free)).font(.system(size: 22, weight: .semibold)).tracking(-0.3)
                        Text(backup.health == .disconnected ? "free when last seen" : "free of \(size(total))").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.secondary)
                    }
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(size(free)) free of \(size(total))").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Text(activity).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.secondary)
                    }
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.24))
                        // Never thinner than it is tall, so a nearly empty drive still shows a dot.
                        Capsule().fill(.white).frame(width: max(geo.size.height, geo.size.width * used))
                    }
                }
                .frame(height: 5)
                .accessibilityHidden(true)
            } else {
                Text("Space unavailable").font(.system(size: 13, weight: .semibold))
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// Time Machine's timeline, laid flat: one tick per scheduled backup over seven days.
struct WeekRuler: View {
    let frequency: Frequency?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let step: CGFloat = 1.5   // one hour; three pixels on a 2x display, so ticks stay even

    var body: some View {
        if frequency == nil {
            Text("Custom schedule").font(.system(size: 10, weight: .medium)).foregroundStyle(Palette.secondary)
                .frame(height: 8)
        } else {
            ruler
        }
    }

    private var ruler: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                ticks(every: 1, height: 4, opacity: 0.55, shown: frequency == .hourly)
                ticks(every: 24, height: 8, opacity: 1, shown: frequency == .hourly || frequency == .daily)
                ticks(every: 168, height: 8, opacity: 1, shown: frequency == .weekly)
                Rectangle().fill(.white.opacity(0.3)).frame(height: 0.5)
            }
            .frame(width: 168 * step, height: 8, alignment: .bottomLeading)
            Spacer(minLength: 0)
            Text("7 days").font(.system(size: 10, weight: .medium)).foregroundStyle(Palette.secondary)
                .frame(height: 8)
        }
        .accessibilityHidden(true)
    }

    private func ticks(every hours: Int, height: CGFloat, opacity: Double, shown: Bool) -> some View {
        Path { path in
            for hour in stride(from: 0, to: 168, by: hours) {
                path.addRect(CGRect(x: CGFloat(hour) * step, y: 0, width: hours == 1 ? 0.5 : 1, height: height))
            }
        }
        .fill(.white.opacity(opacity))
        .frame(height: height)
        .scaleEffect(y: shown || reduceMotion ? 1 : 0.5, anchor: .bottom)
        .opacity(shown ? 1 : 0)
        .animation(.timingCurve(0.23, 1, 0.32, 1, duration: shown ? 0.2 : 0.14), value: shown)
    }
}

struct FrequencyControl<Segment: View>: View {
    let selection: Frequency?
    let compact: Bool
    @ViewBuilder let segment: (Frequency) -> Segment

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Frequency.allCases, id: \.self) { segment($0).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .background {
            GeometryReader { geo in
                let width = geo.size.width / CGFloat(Frequency.allCases.count)
                if let selection, let index = Frequency.allCases.firstIndex(of: selection) {
                    Capsule()
                        .fill(.white.opacity(renderingMode == .fullColor ? 1 : 0.35))
                        .frame(width: width)
                        .offset(x: width * CGFloat(index))
                        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 1), value: index)
                }
            }
        }
        .padding(2)
        .background(Capsule().fill(.white.opacity(0.18)))
        .frame(height: 28)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Backup frequency")
    }
}

struct SegmentLabel: View {
    let frequency: Frequency
    let selected: Bool
    /// Asked for, but macOS hasn't confirmed it yet.
    let pending: Bool
    let compact: Bool
    let tint: Color
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(compact ? frequency.shortTitle : frequency.title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(selected && renderingMode == .fullColor ? tint : .white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { Capsule().fill(.white.opacity(pending && !selected ? 0.28 : 0)) }
            .animation(.easeOut(duration: 0.2), value: selected)
            .scaleEffect(pending && !selected && !reduceMotion ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: pending)
            .contentShape(Capsule())
            .accessibilityLabel(frequency.spoken)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
