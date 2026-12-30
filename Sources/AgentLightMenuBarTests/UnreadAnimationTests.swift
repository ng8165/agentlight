import Foundation
import Testing
@testable import AgentLightMenuBar

private func time(_ seconds: TimeInterval) -> Date { Date(timeIntervalSinceReferenceDate: seconds) }

/// Each change over `duration`, found the way the menu bar finds them.
private func changes(_ motion: LightMotion, from start: TimeInterval = 0, for duration: TimeInterval) -> [Date] {
    Array(sequence(first: time(start)) { motion.nextChange(after: $0) }.dropFirst().prefix { $0 <= time(start + duration + 0.01) })
}

@Test func doubleBlinkDimsTwiceThenRests() {
    let motion = UnreadAnimation.doubleBlink.motion()
    let dim = [0.05, 0.2, 0.35, 0.5, 1.5, 2.9, 3.05].map { motion.look(at: time($0)).opacity < 1 }
    #expect(dim == [true, false, true, false, false, false, true])
}

@Test(arguments: UnreadAnimation.allCases)
func everyWakeUpDrawsSomethingNew(animation: UnreadAnimation) {
    for isSmooth in [false, true] {
        let motion = animation.motion(isSmooth: isSmooth)
        // A real date, where rounding is coarser than near zero.
        let start = 820_000_000.0
        var previous = motion.look(at: time(start))
        let changes = changes(motion, from: start, for: 6)
        for change in changes {
            let look = motion.look(at: change)
            #expect(look != previous)
            previous = look
        }
        #expect(changes.isEmpty == !motion.isMoving)
    }
}

@Test func menuBarRedrawsStayFew() {
    let perSixSeconds = UnreadAnimation.allCases.map { changes($0.motion(), for: 6).count }
    #expect(perSixSeconds == [8, 6, 8, 36, 0, 0])
}

@Test(arguments: UnreadAnimation.allCases)
func lightsNeverVanishOrOutgrowTheirPlace(animation: UnreadAnimation) {
    for step in 0..<600 {
        let look = animation.motion(isSmooth: true).look(at: time(Double(step) / 100))
        #expect((0.2...1).contains(look.opacity))
        #expect((0.4...1).contains(look.scale))
    }
}

@Test func reduceMotionStopsMovementButKeepsUnreadLightsDifferent() {
    for animation in UnreadAnimation.allCases {
        let motion = animation.motion(reduceMotion: true)
        #expect(!motion.isMoving)
        #expect((motion.look(at: time(0)) == LightLook()) == (animation == .steady))
    }
}

@Test func savedAnimationFallsBackToDoubleBlink() throws {
    let name = "AgentLightTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(UnreadAnimation.saved(in: defaults) == .doubleBlink)
    defaults.set("steady", forKey: UnreadAnimation.defaultsKey)
    #expect(UnreadAnimation.saved(in: defaults) == .steady)
    defaults.set("unknown", forKey: UnreadAnimation.defaultsKey)
    #expect(UnreadAnimation.saved(in: defaults) == .doubleBlink)
}
