import AgentStatusCore
import AppKit
import SwiftUI

@main
struct AgentLightMenuBar: App {
    @NSApplicationDelegateAdaptor(StatusBarAppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings { SettingsView(loginItem: appDelegate.loginItem) }
            .hiddenAtLaunch()
    }
}

@MainActor
final class StatusBarAppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private var lights: StatusLightsController?
    private var popover: NSPopover!
    private let viewModel = StatusBarViewModel()
    private let unseenSessions = UnseenSessions()
    let loginItem = LoginItemModel()
    private var server: AgentStatusHTTPServer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let port = UInt16(ProcessInfo.processInfo.environment["AGENT_STATUS_PORT"] ?? "43999") ?? 43999
        server = try? AgentStatusHTTPServer(port: port)
        server?.start()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)
        lights = statusItem.button.map(StatusLightsController.init)

        popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        popover.contentSize = NSSize(width: 370, height: 460)

        viewModel.onChange = { [weak self] in
            guard let self else { return }
            updateLights()
        }
        viewModel.onOpenSession = { [weak self] in self?.popover.performClose(nil) }
        viewModel.startPolling(port: port)
    }

    private func updateLights() {
        let animation = UnreadAnimation.saved()
        // When unread lights look like any other, there is no need to work out which are unread.
        let unseen = animation == .steady ? [] : unseenSessions.update(viewModel.sessions)
        viewModel.showUnseen(unseen)
        lights?.show(viewModel.sessions, unseen: unseen, layout: .saved(), spacing: .saved(), animation: animation)
    }

    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
        unseenSessions.popoverClosed()
        updateLights()
    }

    /// Built each time the popover opens, because SwiftUI keeps updating a closed popover's contents.
    private func makePopoverContent() -> NSViewController {
        NSHostingController(rootView: AgentPopover(viewModel: viewModel) { [weak self] in
            self?.popover.performClose(nil)
            SettingsWindow.open()
        })
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.contentViewController = makePopoverContent()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.becomeKey()
        }
    }
}

@MainActor
final class StatusBarViewModel: ObservableObject {
    @Published private(set) var sessions: [AgentSession] = []
    @Published private(set) var unseen: Set<String> = []
    /// Shown briefly at the bottom of the popover.
    @Published private(set) var notice: String?
    var onChange: (() -> Void)?
    var onOpenSession: (() -> Void)?
    private let names = SessionNames()
    private let opener = SessionOpener()
    private var noticeTimer: Timer?
    private var timer: Timer?
    private var port: UInt16 = 43999

    func showUnseen(_ ids: Set<String>) {
        if ids != unseen { unseen = ids }
    }

    func startPolling(port: UInt16) {
        self.port = port
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            // Scheduled on the main run loop, so it always fires on the main actor.
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        let endpoint = URL(string: "http://127.0.0.1:\(port)/v1/sessions")!
        URLSession.shared.dataTask(with: endpoint) { [weak self] data, _, _ in
            guard let data else { return }
            guard let sessions = try? AgentStatusJSON.makeDecoder().decode([AgentSession].self, from: data) else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.sessions = names.label(sessions)
                onChange?()
            }
        }.resume()
    }

    func open(_ session: AgentSession) {
        if opener.open(session) {
            onOpenSession?()
        } else {
            copyDetails(for: session)
            show(notice: "Not in a desktop app, so its details were copied")
        }
    }

    private func show(notice text: String) {
        notice = text
        noticeTimer?.invalidate()
        noticeTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.notice = nil }
        }
    }

    func copyDetails(for session: AgentSession) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(session.clipboardDetails, forType: .string)
    }
}

private struct AgentPopover: View {
    @ObservedObject var viewModel: StatusBarViewModel
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("AgentLight").font(.headline)
                Spacer()
                Button("Refresh") { viewModel.refresh() }
                    .buttonStyle(.borderless)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            Divider()

            if viewModel.sessions.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "circle").font(.title2).foregroundStyle(.secondary)
                    Text("No agents connected").font(.headline)
                    Text("Start a Claude Code or Codex session with the hooks configured.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(viewModel.sessions) { session in
                            AgentRow(session: session, isUnseen: viewModel.unseen.contains(session.id)) {
                                viewModel.open(session)
                            }
                            .contextMenu {
                                Button("Open") { viewModel.open(session) }
                                Button("Copy Details") { viewModel.copyDetails(for: session) }
                            }
                            Divider().padding(.leading, 16)
                        }
                    }
                }
            }

            Divider()
            HStack {
                Text(viewModel.notice ?? "Click an agent to open it")
                    .font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Button("Settings…", action: onOpenSettings).buttonStyle(.borderless)
                Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.borderless)
            }
            .padding(12)
        }
        .frame(width: 370, height: 460)
    }
}

private struct AgentRow: View {
    let session: AgentSession
    let isUnseen: Bool
    let onClick: () -> Void
    @AppStorage(UnreadAnimation.defaultsKey) private var animation = UnreadAnimation.standard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onClick) {
            HStack(alignment: .top, spacing: 10) {
                StatusLight(color: color, motion: isUnseen ? animation.motion(isSmooth: true, reduceMotion: reduceMotion) : nil)
                    .padding(.top, 5)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(session.label).font(.headline).lineLimit(1)
                        Spacer()
                        Text(session.tool.displayName).font(.caption).foregroundStyle(.secondary)
                    }
                    // A session without a thread name is already labelled with its folder.
                    if folder != session.label {
                        Text(folder).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Text(session.state.displayName + (session.isStaleHeuristic ? " (possibly waiting)" : ""))
                        .font(.subheadline).foregroundStyle(color)
                    Text("Updated \(session.lastUpdated, style: .relative) ago")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
        .help("\(session.label)\n\(session.cwd)")
    }

    private var folder: String { URL(fileURLWithPath: session.cwd).lastPathComponent }

    private var color: Color {
        Color(nsColor: session.state.lightColor)
    }
}
