import AgentStatusCore
import AppKit
import Testing
@testable import AgentLightMenuBar

@Test(arguments: [
    (AggregateState.healthy, "green"), (.running, "yellow"), (.needsAttention, "red")
])
func iconIsDrawnInItsStateColor(state: AggregateState, expected: String) throws {
    let image = try #require(state.menuBarImage)
    let bitmap = try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ))
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    image.draw(in: NSRect(x: 0, y: 0, width: 32, height: 32))

    let center = try #require(bitmap.colorAt(x: 16, y: 16))
    let isRed = center.redComponent > 0.6
    let isGreen = center.greenComponent > 0.6
    let drawn = isRed && isGreen ? "yellow" : isRed ? "red" : isGreen ? "green" : "none"
    #expect(drawn == expected)
}
