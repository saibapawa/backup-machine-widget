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
    @Published var syncs = SMAppService.mainApp.status == .enabled
    @Published var syncError: String?
    var windowOpen = false { didSet { if windowOpen { lookAgain() } } }

    private var watcher: ChangeWatcher?
    private var nap: Task<Void, Never>?
    private var changed = false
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
        watcher = ChangeWatcher(file: URL(fileURLWithPath: "/Library/Preferences/com.apple.TimeMachine.plist")) { [weak self] in
            self?.lookAgain()
        }
        while !Task.isCancelled {
            let justChanged = changed
            changed = false
            await refresh()
            // A change that arrived during the refresh gets another look shortly.
            let pause = changed ? 2 : state.pause(windowOpen: windowOpen, justChanged: justChanged)
            let nap = Task { _ = try? await Task.sleep(for: .seconds(pause)) }
            self.nap = nap
            await nap.value
            if changed { try? await Task.sleep(for: .seconds(windowOpen ? 1 : state.settle)) }
        }
    }

    private func lookAgain() {
        changed = true
        nap?.cancel()
    }

    /// A login item, so the widget keeps up without the window open.
    func setSync(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            syncError = nil
        } catch {
            syncError = "Couldn't change the login item. Check Login Items in System Settings."
        }
        syncs = SMAppService.mainApp.status == .enabled
    }

    func refresh() async {
        schedule = scheduleDaemon.status
        let wasAble = canSet, old = state
        // Only the window shows this, so don't start the root helper just to keep the widget in sync.
        if windowOpen { access = schedule == .enabled ? await HelperClient.scheduleAccess() : .unavailable }
        let new = await HelperClient.state()
        // In the background, a helper that didn't answer in time isn't news.
        if !windowOpen, new == .needsSetup, old != .needsSetup { return }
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
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Keep the widget in sync", isOn: Binding(get: { model.syncs }, set: { model.setSync($0) }))
                Text(model.syncError ?? "Runs quietly from login, so the widget updates soon after you connect a drive or a backup starts or ends.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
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
        if openedForSettings && !model.syncs { return NSApp.terminate(nil) }
        Task { await model.start() }
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !atLogin && !openedForSettings { showWindow() }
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

    /// Stay alive only if the user asked for background syncing.
    func windowWillClose(_ notification: Notification) {
        model.windowOpen = false
        if !model.syncs { NSApp.terminate(nil) }
    }

    private func showWindow() {
        if window == nil {
            let new = NSWindow(contentViewController: NSHostingController(rootView: ContentView(model: model)))
            new.title = "Backup Machine Widget"
            new.styleMask = [.titled, .closable]
            new.isReleasedWhenClosed = false
            new.delegate = self
            new.center()
            window = new
        }
        model.windowOpen = true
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
