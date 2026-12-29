import AgentStatusCore
import Foundation
import Testing
@testable import AgentLightMenuBar

private func time(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: 1_000_000 + seconds) }

private func session(_ id: String, _ state: AgentState = .finished, at seconds: TimeInterval) -> AgentSession {
    AgentSession(id: id, tool: .claude, cwd: "/tmp/\(id)", state: state, lastUpdated: time(seconds))
}

@MainActor
private final class FakeClaude {
    var opened: [String: Date] = [:]
    /// Nil when the unread list cannot be read.
    var unread: Set<String>?
    var savedAt = time(1_000)
    var isInFront = false
    var reads = 0
    lazy var unseen = UnseenSessions(
        threads: { [unowned self] in
            reads += 1
            return opened.reduce(into: [:]) { $0[$1.key] = ClaudeThreads.Thread(id: "local_\($1.key)", lastOpened: $1.value) }
        },
        unreadList: { [unowned self] in unread.map { .init(threadIDs: $0, savedAt: savedAt) } },
        isClaudeInFront: { [unowned self] in isInFront }
    )
}

@MainActor
@Test func finishedThreadIsUnseenUntilItIsOpened() {
    let claude = FakeClaude()
    claude.opened = ["a": time(0), "b": time(5)]
    let sessions = [session("a", at: 10), session("b", .running, at: 10)]
    #expect(claude.unseen.update(sessions) == ["a"])
    // Opening another thread or using the popover does not count.
    claude.opened["b"] = time(20)
    claude.unseen.popoverClosed()
    #expect(claude.unseen.update(sessions) == ["a"])
    claude.opened["a"] = time(30)
    #expect(claude.unseen.update(sessions) == [])
    // Finishing again starts it over.
    #expect(claude.unseen.update([session("a", at: 40)]) == ["a"])
}

@MainActor
@Test func threadThatFinishesOnScreenIsSeenEvenAfterLookingAway() {
    let claude = FakeClaude()
    claude.opened = ["a": time(5), "b": time(0)]
    claude.isInFront = true
    let sessions = [session("a", at: 10), session("b", at: 10)]
    #expect(claude.unseen.update(sessions) == ["b"])
    claude.isInFront = false
    #expect(claude.unseen.update(sessions) == ["b"])
}

@MainActor
@Test func lastOpenedThreadIsUnseenWhileAnotherAppIsInFront() {
    let claude = FakeClaude()
    claude.opened = ["a": time(5)]
    #expect(claude.unseen.update([session("a", at: 10)]) == ["a"])
    claude.isInFront = true
    #expect(claude.unseen.update([session("a", at: 10)]) == [])
}

@MainActor
@Test func sessionOutsideTheClaudeAppIsSeenOnceThePopoverCloses() {
    let claude = FakeClaude()
    let sessions = [session("codex", at: 10)]
    #expect(claude.unseen.update(sessions) == ["codex"])
    claude.unseen.popoverClosed()
    #expect(claude.unseen.update(sessions) == [])
    #expect(claude.unseen.update([session("codex", at: 20)]) == ["codex"])
}

@MainActor
@Test func threadsFollowTheUnreadListWhenItCanBeRead() {
    let claude = FakeClaude()
    claude.opened = ["finished": time(0), "marked": time(50), "stopped": time(50), "read": time(0)]
    claude.isInFront = true
    // Marked by hand after being opened, and one that is still unread although Claude is in front.
    claude.unread = ["local_finished", "local_marked", "local_stopped"]
    let sessions = [
        session("finished", at: 10), session("marked", at: 10), session("stopped", .idle, at: 10),
        session("read", at: 10), session("codex", at: 10)
    ]
    #expect(claude.unseen.update(sessions) == ["finished", "marked", "stopped", "codex"])
    claude.unread = []
    #expect(claude.unseen.update(sessions) == ["codex"])
    // Losing the list does not bring back what was already read.
    claude.unread = nil
    claude.isInFront = false
    #expect(claude.unseen.update(sessions) == ["codex"])
}

@MainActor
@Test func openedTimeIsUsedUntilTheUnreadListCatchesUp() {
    let claude = FakeClaude()
    let sessions = [session("a", at: 10)]
    // Just finished, but the list was saved before that.
    claude.opened = ["a": time(0)]
    claude.unread = []
    claude.savedAt = time(9)
    #expect(claude.unseen.update(sessions) == ["a"])
    claude.unread = ["local_a"]
    claude.savedAt = time(15)
    #expect(claude.unseen.update(sessions) == ["a"])
    // Just opened, but the list still says unread.
    claude.opened["a"] = time(20)
    #expect(claude.unseen.update(sessions) == [])
    // Marked unread by hand afterwards.
    claude.savedAt = time(30)
    #expect(claude.unseen.update(sessions) == ["a"])
}

@MainActor
@Test func unreadThreadDoesNotPulseWhileItIsRunningOrWaiting() {
    let claude = FakeClaude()
    claude.opened = ["a": time(0)]
    claude.unread = ["local_a"]
    #expect(claude.unseen.update([session("a", .running, at: 10)]) == [])
    #expect(claude.unseen.update([session("a", .awaitingInput, at: 10)]) == [])
}

@MainActor
@Test func claudeFilesAreOnlyReadWhenASessionIsResting() {
    let claude = FakeClaude()
    let sessions = [session("a", .running, at: 10), session("b", .awaitingInput, at: 10)]
    #expect(claude.unseen.update(sessions) == [])
    #expect(claude.reads == 0)
}

@MainActor
@Test func threadFilesAreReadAndBrokenOnesSkipped() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "AgentLightTests-\(UUID().uuidString)")
    let nested = directory.appending(path: "account/organization")
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    func write(_ name: String, _ text: String, modified: TimeInterval) throws {
        let file = nested.appending(path: name)
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: time(modified)], ofItemAtPath: file.path)
    }
    func thread(_ id: String, opened: TimeInterval) -> ClaudeThreads.Thread { .init(id: id, lastOpened: time(opened)) }
    try write("local_1.json", #"{"sessionId":"local_1","cliSessionId":"a","lastFocusedAt":1000000500,"title":"Ignored"}"#, modified: 1)
    try write("local_2.json", #"{"sessionId":"local_2","cliSessionId":"b"}"#, modified: 1)
    try write("local_3.json", "not json", modified: 1)
    try write("other.json", #"{"sessionId":"x","cliSessionId":"c","lastFocusedAt":1000000500}"#, modified: 1)

    let threads = ClaudeThreads(directory: directory)
    let neverOpened = ClaudeThreads.Thread(id: "local_2", lastOpened: .distantPast)
    #expect(threads.current() == ["a": thread("local_1", opened: 0.5), "b": neverOpened])
    try write("local_1.json", #"{"sessionId":"local_1","cliSessionId":"a","lastFocusedAt":1000009000}"#, modified: 2)
    #expect(threads.current() == ["a": thread("local_1", opened: 9), "b": neverOpened])
    // Caught halfway through being written.
    try write("local_1.json", #"{"sessionId":"local_1","#, modified: 3)
    #expect(threads.current() == ["a": thread("local_1", opened: 9), "b": neverOpened])
    #expect(ClaudeThreads(directory: directory.appending(path: "missing")).current() == [:])
}

@Test func pulseFadesDownAndBackWithoutDisappearing() {
    #expect(abs(Pulse.opacity(at: 0) - 1) < 0.001)
    #expect(abs(Pulse.opacity(at: Pulse.period / 2) - Pulse.lowestOpacity) < 0.001)
    #expect(abs(Pulse.opacity(at: Pulse.period) - 1) < 0.001)
    #expect(Pulse.lowestOpacity > 0)
}

@Test func pulseIsOnUntilItIsTurnedOff() throws {
    let name = "AgentLightTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(Pulse.isEnabled(in: defaults))
    defaults.set(false, forKey: Pulse.defaultsKey)
    #expect(!Pulse.isEnabled(in: defaults))
    defaults.set(true, forKey: Pulse.defaultsKey)
    #expect(Pulse.isEnabled(in: defaults))
}
