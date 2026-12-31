import AppIntents
import OSLog
import SwiftUI
import WidgetKit

// One parameterless intent per choice. Tailscale Switch showed that a widget intent's
// parameter can arrive nil, which makes the system cancel the click.
struct BackUpManuallyIntent: AppIntent {
    static let title: LocalizedStringResource = "Back Up Manually"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult { await apply(.manual); return .result() }
}
struct BackUpHourlyIntent: AppIntent {
    static let title: LocalizedStringResource = "Back Up Hourly"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult { await apply(.hourly); return .result() }
}
struct BackUpDailyIntent: AppIntent {
    static let title: LocalizedStringResource = "Back Up Daily"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult { await apply(.daily); return .result() }
}
struct BackUpWeeklyIntent: AppIntent {
    static let title: LocalizedStringResource = "Back Up Weekly"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult { await apply(.weekly); return .result() }
}

/// Never throws: the reload that follows shows whichever schedule macOS really has.
private func apply(_ frequency: Frequency) async {
    do { try await HelperClient.setFrequency(frequency) } catch {
        Logger(subsystem: "local.backupmachinewidget", category: "widget")
            .error("\(frequency.rawValue, privacy: .public) failed: \(error, privacy: .public)")
    }
}

struct Entry: TimelineEntry {
    let date: Date
    let state: CardState
    let canSet: Bool
}

struct Provider: TimelineProvider {
    private let sample = Entry(date: .now, state: .ready(.sample), canSet: true)
    func placeholder(in context: Context) -> Entry { sample }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        if context.isPreview { return completion(sample) }
        Task { completion(await load()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task {
            let entry = await load()
            // An unreachable helper is usually momentary, so look again soon.
            let wait: TimeInterval = entry.state == .needsSetup ? 60 : 15 * 60
            completion(Timeline(entries: [entry], policy: .after(.now + wait)))
        }
    }

    private func load() async -> Entry {
        async let state = HelperClient.state()
        async let access = HelperClient.scheduleAccess()
        return await Entry(date: .now, state: state, canSet: access == .ready)
    }
}

/// WidgetKit flips `isOn` the moment a segment is clicked, which gives instant feedback.
struct SegmentStyle: ToggleStyle {
    let frequency: Frequency
    let selected: Bool
    let compact: Bool
    let tint: Color
    func makeBody(configuration: Configuration) -> some View {
        SegmentLabel(frequency: frequency, selected: selected, pending: configuration.isOn, compact: compact, tint: tint)
    }
}

struct WidgetView: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family

    private var compact: Bool { family == .systemSmall }
    private var selection: Frequency? {
        if case .ready(let backup) = entry.state { backup.frequency } else { nil }
    }

    var body: some View {
        BackupCard(state: entry.state, compact: compact) { segment($0) }
            .containerBackground(Palette.card(entry.state), for: .widget)
            .widgetURL(url)
    }

    private var url: URL? {
        if entry.state == .needsSetup || (compact && !entry.canSet) { return URL(string: "backupmachinewidget://setup") }
        return URL(string: "backupmachinewidget://settings")
    }

    @ViewBuilder private func segment(_ frequency: Frequency) -> some View {
        if entry.canSet {
            switch frequency {
            case .manual: toggle(frequency, BackUpManuallyIntent())
            case .hourly: toggle(frequency, BackUpHourlyIntent())
            case .daily: toggle(frequency, BackUpDailyIntent())
            case .weekly: toggle(frequency, BackUpWeeklyIntent())
            }
        } else {
            Link(destination: URL(string: "backupmachinewidget://setup")!) {
                SegmentLabel(frequency: frequency, selected: selection == frequency, pending: false,
                             compact: compact, tint: Palette.card(entry.state))
            }
        }
    }

    private func toggle(_ frequency: Frequency, _ intent: some AppIntent) -> some View {
        Toggle(frequency.title, isOn: selection == frequency, intent: intent)
            .toggleStyle(SegmentStyle(frequency: frequency, selected: selection == frequency,
                                      compact: compact, tint: Palette.card(entry.state)))
    }
}

@main
struct BackupMachineWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BackupMachineWidget", provider: Provider()) { WidgetView(entry: $0) }
            .configurationDisplayName("Backup Machine")
            .description("See your backup drive's health and space, and change how often it backs up.")
            .supportedFamilies([.systemSmall, .systemMedium])
            .contentMarginsDisabled()
    }
}
