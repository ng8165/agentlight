import AgentStatusCore
import Foundation
import Testing
@testable import AgentLightMenuBar

private func session(_ id: String, _ tool: AgentTool) -> AgentSession {
    AgentSession(id: id, tool: tool, cwd: "/tmp/project", state: .running)
}

private func withTemporaryDirectory(_ body: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "AgentLightTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(directory)
}

@MainActor
@Test func sessionsAreLabelledWithTheirThreadName() {
    func thread(_ title: String?) -> ClaudeThreads.Thread { .init(id: "local_1", lastOpened: .distantPast, title: title) }
    let names = SessionNames(
        claudeThreads: { ["named": thread("Fix\n the  build"), "untitled": thread(nil), "blank": thread(" \n")] },
        codexNames: { ["codex": "Respond to greeting", "named": "Not this one"] }
    )
    let labelled = names.label([
        session("named", .claude), session("codex", .codex),
        session("untitled", .claude), session("blank", .claude), session("terminal", .claude)
    ])
    #expect(labelled.map(\.label) == ["Fix the build", "Respond to greeting", "project", "project", "project"])
    #expect(labelled.map(\.id) == ["named", "codex", "untitled", "blank", "terminal"])
}

@MainActor
@Test func filesAreOnlyReadForToolsWithSessions() {
    var reads: [String] = []
    let names = SessionNames(claudeThreads: { reads.append("claude"); return [:] }, codexNames: { reads.append("codex"); return [:] })
    _ = names.label([])
    #expect(reads == [])
    _ = names.label([session("a", .codex), session("b", .codex)])
    #expect(reads == ["codex"])
}

@MainActor
@Test func codexNamesFollowTheIndex() throws {
    try withTemporaryDirectory { directory in
        let file = directory.appending(path: "session_index.jsonl")
        let names = CodexThreadNames(file: file)
        #expect(names.current() == [:])

        try Data("{\"id\":\"a\",\"thread_name\":\"Old\"}\nnot json\n{\"id\":\"b\",\"thread_name\":\"Other\"}\n{\"id\":\"a\",\"thread_name\":\"New\"}\n".utf8).write(to: file)
        #expect(names.current() == ["a": "New", "b": "Other"])

        try Data("{\"id\":\"a\",\"thread_name\":\"Newer\"}\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 60)], ofItemAtPath: file.path)
        #expect(names.current()["a"] == "Newer")
    }
}
