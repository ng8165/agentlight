import AgentStatusCore
import AppKit

/// Works out which sessions have something you have not looked at yet.
///
/// Threads in the Claude desktop app follow its unread list. Until that is up to date, or if it cannot be
/// read, a thread counts as unseen until it is opened after finishing. Other sessions are unseen until the popover has shown them.
@MainActor
final class UnseenSessions {
    private let threads: () -> [String: ClaudeThreads.Thread]
    private let unreadList: () -> ClaudeUnreadList.Snapshot?
    private let isClaudeInFront: () -> Bool
    /// Claude marks a thread unread just after it finishes.
    private static let markingDelay: TimeInterval = 2
    /// The latest result seen for each session, so looking away again does not make it unseen.
    private var seen: [String: Date] = [:]
    /// Unseen sessions that are not in the Claude app, such as Codex and terminal sessions.
    private var untracked: [String: Date] = [:]

    init(
        threads: @escaping () -> [String: ClaudeThreads.Thread],
        unreadList: @escaping () -> ClaudeUnreadList.Snapshot?,
        isClaudeInFront: @escaping () -> Bool
    ) {
        self.threads = threads
        self.unreadList = unreadList
        self.isClaudeInFront = isClaudeInFront
    }

    convenience init() {
        let threads = ClaudeThreads()
        let unread = ClaudeUnreadList()
        self.init(threads: threads.current, unreadList: unread.current) {
            NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.anthropic.claudefordesktop"
        }
    }

    func update(_ sessions: [AgentSession]) -> Set<String> {
        seen = seen.filter { entry in sessions.contains { $0.id == entry.key } }
        untracked = [:]
        // Running and waiting sessions have their own colours. Claude's files are only read for the others.
        let resting = sessions.filter { $0.state == .finished || $0.state == .idle }
        guard !resting.isEmpty else { return [] }

        let threads = threads()
        let unread = unreadList()
        // A thread that finishes while it is on screen is not opened again, so it counts as seen.
        let onScreen = isClaudeInFront() ? threads.max { $0.value.lastOpened < $1.value.lastOpened }?.key : nil
        var unseen: Set<String> = []
        for session in resting {
            let thread = threads[session.id]
            // Until the list has been saved again, the opened time says more about what just happened.
            if let thread, let unread,
               unread.savedAt >= max(thread.lastOpened, session.lastUpdated + Self.markingDelay) {
                if unread.threadIDs.contains(thread.id) {
                    unseen.insert(session.id)
                } else {
                    seen[session.id] = session.lastUpdated
                }
                continue
            }
            guard session.state == .finished, session.lastUpdated > seen[session.id] ?? .distantPast else { continue }
            if let thread, session.id == onScreen || thread.lastOpened >= session.lastUpdated {
                seen[session.id] = session.lastUpdated
            } else {
                unseen.insert(session.id)
                if thread == nil { untracked[session.id] = session.lastUpdated }
            }
        }
        return unseen
    }

    /// The popover is the only place an untracked session is looked at. It counts once the popover
    /// closes, so that the session still pulses while the popover is showing it.
    func popoverClosed() {
        seen.merge(untracked) { $1 }
        untracked = [:]
    }
}
