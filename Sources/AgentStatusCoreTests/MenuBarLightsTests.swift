import Foundation
import Testing
@testable import AgentStatusCore

private func session(_ id: String, _ state: AgentState, started: TimeInterval) -> AgentSession {
    AgentSession(id: id, tool: .claude, cwd: "/tmp/\(id)", state: state,
                 startedAt: Date(timeIntervalSince1970: started))
}

@Test func lightsAreOrderedByStartWhateverTheirState() {
    let sessions = [session("c", .awaitingInput, started: 3), session("a", .finished, started: 1), session("b", .running, started: 2)]
    let lights = MenuBarLights(sessions: sessions, limit: 5)
    #expect(lights.lights.map(\.sessionID) == ["a", "b", "c"])
    #expect(lights.overflowText == "")
    #expect(lights.lights.map(\.summary) == ["a: Finished", "b: Running", "c: Awaiting input"])
}

@Test func overflowHidesFinishedSessionsBeforeRunningOnes() {
    let sessions = [
        session("a", .finished, started: 1), session("b", .finished, started: 2), session("c", .running, started: 3),
        session("d", .running, started: 4), session("e", .awaitingInput, started: 5)
    ]
    let lights = MenuBarLights(sessions: sessions, limit: 3)
    #expect(lights.lights.map(\.sessionID) == ["c", "d", "e"])
    #expect(lights.overflowText == " +2")
}

@Test func sessionsAwaitingInputAreShownEvenPastTheLimit() {
    let waiting = (1...4).map { session("w\($0)", .awaitingInput, started: TimeInterval($0)) }
    let lights = MenuBarLights(sessions: [session("r", .running, started: 0)] + waiting, limit: 2)
    #expect(lights.lights.map(\.sessionID) == ["w1", "w2", "w3", "w4"])
    #expect(lights.overflowText == " +1")
}

@Test func laterEventsKeepASessionsStartTime() {
    let store = AgentStateStore()
    let start = Date(timeIntervalSince1970: 1_000)
    for (offset, state) in [(0.0, AgentState.running), (30, .finished)] {
        store.apply(AgentEvent(sessionID: "s", tool: .claude, cwd: "/tmp/project", state: state, timestamp: start.addingTimeInterval(offset)))
    }
    let session = store.snapshot(now: start.addingTimeInterval(30)).first
    #expect(session?.startedAt == start)
    #expect(session?.lastUpdated == start.addingTimeInterval(30))
}

@Test func sessionsWithTheSameNameKeepTheirOrder() {
    let store = AgentStateStore()
    let start = Date(timeIntervalSince1970: 1_000)
    let ids = (0..<8).map { "s\($0)" }
    for (index, id) in ids.enumerated().reversed() {
        store.apply(AgentEvent(sessionID: id, tool: .claude, cwd: "/tmp/project", state: .running, timestamp: start.addingTimeInterval(TimeInterval(index))))
    }
    #expect(store.snapshot(now: start.addingTimeInterval(10)).map(\.id) == ids)
}

@Test func unseenSessionsAreMarkedAndPreferredWhenSpaceIsShort() {
    let sessions = [session("a", .finished, started: 1), session("b", .running, started: 2), session("c", .finished, started: 3)]
    let lights = MenuBarLights(sessions: sessions, limit: 1, unseen: ["c"])
    #expect(lights.lights.map(\.summary) == ["c: Finished, not opened yet"])
    #expect(lights != MenuBarLights(sessions: sessions, limit: 1, unseen: []))
}
