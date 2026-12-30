import AgentStatusCore
import Foundation
import Testing
@testable import AgentLightMenuBar

private let codexID = "01a2bfb8-eba6-7900-a98a-7bb26fc25389"

private func session(_ id: String, _ tool: AgentTool) -> AgentSession {
    AgentSession(id: id, tool: tool, cwd: "/tmp/project", state: .finished)
}

@MainActor
private func link(_ session: AgentSession, claudeThread: String? = nil, inCodexApp: Bool = false) -> String? {
    SessionOpener(claudeThreadID: { _ in claudeThread }, isCodexAppThread: { _ in inCodexApp }, openURL: { _ in true })
        .link(for: session)?.absoluteString
}

@MainActor
@Test func desktopSessionsLinkToTheirThread() {
    #expect(link(session("s1", .claude), claudeThread: "local_ab-12") == "claude://claude.ai/epitaxy/local_ab-12")
    #expect(link(session(codexID, .codex), inCodexApp: true) == "codex://threads/\(codexID)")
}

@MainActor
@Test func otherSessionsAndUnsafeIDsHaveNoLink() {
    #expect(link(session("s1", .claude)) == nil)
    #expect(link(session("s1", .claude), claudeThread: "local_a/../../new?q=x") == nil)
    #expect(link(session(codexID, .codex)) == nil)
    #expect(link(session("new?prompt=x", .codex), inCodexApp: true) == nil)
}

@MainActor
@Test func openReportsWhetherTheAppAcceptedTheLink() {
    for accepted in [true, false] {
        var opened: [URL] = []
        let opener = SessionOpener(claudeThreadID: { _ in "local_1" }, isCodexAppThread: { _ in false }) {
            opened.append($0)
            return accepted
        }
        #expect(opener.open(session("s1", .claude)) == accepted)
        #expect(opened.count == 1)
        #expect(!opener.open(session(codexID, .codex)))
        #expect(opened.count == 1)
    }
}

@Test func codexThreadsAreMatchedByWhereTheyStarted() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "AgentLightTests-\(UUID().uuidString)")
    let day = directory.appending(path: "2026/12/28")
    try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    // Real first lines hold long instructions, so make one longer than a single read.
    let padding = String(repeating: "x", count: 100_000)
    func add(_ id: String, _ line: String) throws {
        try Data((line + "\n{\"type\":\"message\"}\n").utf8).write(to: day.appending(path: "rollout-2026-12-28T10-00-00-\(id).jsonl"))
    }
    try add("app", #"{"payload":{"instructions":"\#(padding)","originator":"Codex Desktop"}}"#)
    try add("terminal", #"{"payload":{"originator":"codex_cli_rs"}}"#)
    try add("broken", "not json")

    #expect(CodexThreads.startedInApp("app", directory: directory))
    for id in ["terminal", "broken", "missing"] {
        #expect(!CodexThreads.startedInApp(id, directory: directory), "\(id)")
    }
}
