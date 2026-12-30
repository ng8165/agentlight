import AgentStatusCore
import AppKit
import Testing
@testable import AgentLightMenuBar

private func session(_ id: Int, _ state: AgentState) -> AgentSession {
    AgentSession(id: "\(id)", tool: .claude, cwd: "/tmp/project", state: state,
                 lastUpdated: Date(timeIntervalSince1970: TimeInterval(id)))
}

@MainActor
@Test(arguments: LightsLayout.allCases)
func eachLightIsDrawnInItsOwnStateColor(layout: LightsLayout) throws {
    let lights = MenuBarLights(sessions: [session(1, .running), session(2, .awaitingInput), session(3, .finished)], limit: 5)
    let image = lights.image(layout: layout)
    let bitmap = try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(image.size.width), pixelsHigh: Int(image.size.height),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ))
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    image.draw(in: NSRect(origin: .zero, size: image.size))

    let drawn = try layout.lightRects(count: 3).map { rect in
        // Bitmap rows count down from the top.
        let center = try #require(bitmap.colorAt(x: Int(rect.midX), y: Int(image.size.height - rect.midY)))
        let isRed = center.redComponent > 0.6
        let isGreen = center.greenComponent > 0.6
        return isRed && isGreen ? "yellow" : isRed ? "red" : isGreen ? "green" : "none"
    }
    #expect(drawn == ["yellow", "red", "green"])
}

@Test(arguments: LightsLayout.allCases, LightSpacing.allCases)
func lightsFitTheImageAndStayApart(layout: LightsLayout, spacing: LightSpacing) {
    for count in 1...layout.limit {
        let rects = layout.lightRects(count: count, spacing: spacing)
        let bounds = NSRect(origin: .zero, size: layout.imageSize(count: count, spacing: spacing)).insetBy(dx: -0.001, dy: -0.001)
        #expect(rects.count == count)
        #expect(rects.allSatisfy(bounds.contains))
        for (index, rect) in rects.enumerated() {
            for other in rects[(index + 1)...] {
                #expect(hypot(rect.midX - other.midX, rect.midY - other.midY) >= rect.width + 0.99)
            }
        }
    }
}

@Test func rowGrowsWhileRingKeepsItsSize() {
    #expect(LightsLayout.row.imageSize(count: 0) == LightsLayout.row.imageSize(count: 1))
    #expect(LightsLayout.row.imageSize(count: 3).width > LightsLayout.row.imageSize(count: 2).width)
    #expect(LightsLayout.ring.imageSize(count: 1) == LightsLayout.ring.imageSize(count: 8))
}

@Test func ringGoesClockwiseFromTheTop() {
    let rects = LightsLayout.ring.lightRects(count: 4)
    #expect(rects.max { $0.midY < $1.midY } == rects[0])
    #expect(rects.max { $0.midX < $1.midX } == rects[1])
    #expect(rects.min { $0.midY < $1.midY } == rects[2])
    #expect(rects.min { $0.midX < $1.midX } == rects[3])
}

@Test func hoverAreasCoverTheirLightsWithoutOverlapping() throws {
    let imageRect = NSRect(x: 6, y: 1, width: 43, height: 20)
    for spacing in LightSpacing.allCases {
        let areas = try #require(LightsLayout.row.hoverRects(count: 3, spacing: spacing, imageRect: imageRect))
        for (area, light) in zip(areas, LightsLayout.row.lightRects(count: 3, spacing: spacing)) {
            #expect(area.contains(light.offsetBy(dx: imageRect.minX, dy: imageRect.minY)))
        }
        #expect(areas[0].maxX == areas[1].minX && areas[1].maxX == areas[2].minX)
    }
    #expect(LightsLayout.ring.hoverRects(count: 3, imageRect: imageRect) == nil)
}

@Test func savedLayoutFallsBackToARow() throws {
    let name = "AgentLightTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(LightsLayout.saved(in: defaults) == .row)
    defaults.set("ring", forKey: LightsLayout.defaultsKey)
    #expect(LightsLayout.saved(in: defaults) == .ring)
    defaults.set("unknown", forKey: LightsLayout.defaultsKey)
    #expect(LightsLayout.saved(in: defaults) == .row)
}

@MainActor
@Test func onlyUnseenLightsFade() throws {
    let sessions = [session(1, .finished), session(2, .finished)]
    let image = MenuBarLights(sessions: sessions, limit: 5, unseen: ["1"]).image(layout: .row, unseenLook: LightLook(opacity: 0.3))
    let bitmap = try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(image.size.width), pixelsHigh: Int(image.size.height),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ))
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    image.draw(in: NSRect(origin: .zero, size: image.size))
    let alphas = LightsLayout.row.lightRects(count: 2).map { bitmap.colorAt(x: Int($0.midX), y: Int($0.midY))?.alphaComponent ?? 0 }
    #expect(abs(alphas[0] - 0.3) < 0.02)
    #expect(alphas[1] > 0.98)
}

@MainActor
@Test func hollowLightsHaveAnEmptyMiddle() throws {
    let image = MenuBarLights(sessions: [session(1, .finished)], limit: 5, unseen: ["1"])
        .image(layout: .row, unseenLook: LightLook(isHollow: true))
    let bitmap = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init))
    let scale = CGFloat(bitmap.pixelsWide) / image.size.width
    let light = LightsLayout.row.lightRects(count: 1)[0]
    let middle = bitmap.colorAt(x: Int(light.midX * scale), y: Int(light.midY * scale))
    let edge = bitmap.colorAt(x: Int((light.minX + 1.4) * scale), y: Int(light.midY * scale))
    #expect(middle?.alphaComponent ?? 0 < 0.02)
    #expect(edge?.alphaComponent ?? 0 > 0.9)
}

@Test(arguments: LightsLayout.allCases)
func eachSpacingIsWiderThanTheLast(layout: LightsLayout) {
    for count in 2...layout.limit {
        let gaps = LightSpacing.allCases.map { spacing in
            let rects = layout.lightRects(count: count, spacing: spacing)
            return hypot(rects[0].midX - rects[1].midX, rects[0].midY - rects[1].midY) - rects[0].width
        }
        #expect(gaps[0] + 0.9 < gaps[1] && gaps[1] + 0.9 < gaps[2])
        #expect(layout.lightRects(count: count, spacing: .wide)[0].width >= 3.5)
    }
}

@Test func savedSpacingFallsBackToNormal() throws {
    let name = "AgentLightTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(LightSpacing.saved(in: defaults) == .normal)
    defaults.set("wide", forKey: LightSpacing.defaultsKey)
    #expect(LightSpacing.saved(in: defaults) == .wide)
    defaults.set("unknown", forKey: LightSpacing.defaultsKey)
    #expect(LightSpacing.saved(in: defaults) == .normal)
}
