import AppKit
import ServiceManagement
import SwiftUI
import WidgetKit

@MainActor final class Model: ObservableObject {
    @Published var state: CardState = .needsSetup
    @Published var requested: Frequency?
    @Published var schedule: SMAppService.Status = .notRegistered
    @Published var access = HelperClient.Access.unavailable
    @Published var error: String?

    private let statusAgent = SMAppService.agent(plistName: "local.backupmachinewidget.status.plist")
    private let scheduleDaemon = SMAppService.daemon(plistName: "local.backupmachinewidget.schedule.plist")

    var canSet: Bool { access == .ready }

    var frequency: Frequency? {
        if let requested { return requested }
        if case .ready(let backup) = state { return backup.frequency }
        return nil
    }

    /// The read-only agent needs no approval, and the widget can't show anything without it.
    func start() async {
        if statusAgent.status != .enabled {
            do { try statusAgent.register() } catch {
                self.error = "Couldn't start the status helper. Check Login Items in System Settings."
            }
        }
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: .seconds(15))
        }
    }

    func refresh() async {
        schedule = scheduleDaemon.status
        let wasAble = canSet, old = state
        access = schedule == .enabled ? await HelperClient.scheduleAccess() : .unavailable
        let new = await HelperClient.state()
        if requested == nil { state = new }
        if canSet != wasAble || state.reloadKey != old.reloadKey { WidgetCenter.shared.reloadAllTimelines() }
    }

    func allowScheduleChanges() {
        error = nil
        if access == .needsFullDiskAccess {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles")!)
            return
        }
        try? scheduleDaemon.register()   // throws while approval is pending; the status below says which
        schedule = scheduleDaemon.status
        if schedule == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        else if schedule != .enabled { error = "Couldn't add the helper. Move the app to Applications and try again." }
    }

    func set(_ frequency: Frequency) {
        guard canSet else { return allowScheduleChanges() }
        requested = frequency
        error = nil
        Task {
            do { try await HelperClient.setFrequency(frequency) } catch { self.error = error.localizedDescription }
            let new = await HelperClient.state()
            if requested == frequency { requested = nil; state = new }
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}

private extension CardState {
    /// Ignores byte counts and progress, which change constantly during a backup.
    var reloadKey: String {
        guard case .ready(let b) = self else { return "\(self)" }
        return "\(b.driveName) \(b.health) \(b.isBackingUp) \(b.frequency?.rawValue ?? "") \(b.lastBackup?.description ?? "")"
    }
}

struct SegmentButtonStyle: ButtonStyle {
    let frequency: Frequency
    let selected: Bool
    let tint: Color
    func makeBody(configuration: Configuration) -> some View {
        SegmentLabel(frequency: frequency, selected: selected, pending: configuration.isPressed, compact: false, tint: tint)
    }
}

struct ContentView: View {
    @ObservedObject var model: Model

    private var shown: CardState {
        guard case .ready(var backup) = model.state else { return model.state }
        backup.frequency = model.frequency
        return .ready(backup)
    }

    private var setupText: String {
        if model.access == .needsFullDiskAccess {
            return "One step left: turn on Backup Machine Widget under Full Disk Access. If it isn't listed, click + and choose it from Applications."
        }
        return model.schedule == .requiresApproval
            ? "Turn on Backup Machine Widget under Login Items & Extensions."
            : "macOS protects the backup schedule. Changing it from the widget needs your approval once."
    }

    private var setupButton: String {
        if model.access == .needsFullDiskAccess { return "Open Full Disk Access" }
        return model.schedule == .requiresApproval ? "Open Login Items" : "Allow Frequency Changes"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            BackupCard(state: shown, compact: false) { frequency in
                Button(frequency.title) { model.set(frequency) }
                    .buttonStyle(SegmentButtonStyle(frequency: frequency, selected: model.frequency == frequency,
                                                    tint: Palette.card(shown)))
            }
            .frame(width: 344, height: 160)
            .background(Palette.card(shown))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

            VStack(alignment: .leading, spacing: 8) {
                if model.canSet {
                    Label("Frequency changes are allowed", systemImage: "checkmark.circle.fill")
                } else {
                    Text(setupText)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(setupButton) {
                        model.allowScheduleChanges()
                    }
                }
                if let error = model.error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Text("To add the widget, right-click the desktop, choose Edit Widgets, and search for Backup Machine.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 344)
        .padding(24)
    }
}

func openTimeMachineSettings() {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Time-Machine-Settings.extension")!)
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = Model()
    private var window: NSWindow?
    private var openedForSettings = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        if openedForSettings { return NSApp.terminate(nil) }
        showWindow()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.first?.host() == "settings" else { return showWindow() }
        openTimeMachineSettings()
        if window == nil { openedForSettings = true }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }

    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }

    private func showWindow() {
        if window == nil {
            Task { await model.start() }
            let new = NSWindow(contentViewController: NSHostingController(rootView: ContentView(model: model)))
            new.title = "Backup Machine Widget"
            new.styleMask = [.titled, .closable]
            new.isReleasedWhenClosed = false
            new.delegate = self
            new.center()
            window = new
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

if let flag = CommandLine.arguments.firstIndex(of: "--render"), CommandLine.arguments.count > flag + 1 {
    MainActor.assumeIsolated { renderSheet(to: CommandLine.arguments[flag + 1]) }
    exit(0)
}
if let flag = CommandLine.arguments.firstIndex(of: "--render-docs"), CommandLine.arguments.count > flag + 1 {
    do { try MainActor.assumeIsolated { try renderPictures(to: URL(fileURLWithPath: CommandLine.arguments[flag + 1])) } }
    catch { print("Couldn't draw the pictures: \(error)"); exit(1) }
    exit(0)
}
if let flag = CommandLine.arguments.firstIndex(of: "--render-icon"), CommandLine.arguments.count > flag + 1 {
    do { try MainActor.assumeIsolated { try renderIcon(to: URL(fileURLWithPath: CommandLine.arguments[flag + 1])) } }
    catch { print("Couldn't draw the icon: \(error)"); exit(1) }
    exit(0)
}
let delegate = MainActor.assumeIsolated { AppDelegate() }
NSApplication.shared.delegate = delegate
NSApplication.shared.run()
