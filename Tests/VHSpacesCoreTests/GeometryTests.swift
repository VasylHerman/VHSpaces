import Testing

@testable import VHSpacesCore

@Suite("Geometry")
struct GeometryTests {
    let rect = Rect(x: 10, y: 20, width: 100, height: 50)

    @Test("edges and center")
    func edges() {
        #expect(rect.minX == 10)
        #expect(rect.maxX == 110)
        #expect(rect.minY == 20)
        #expect(rect.maxY == 70)
        #expect(rect.center == Point(x: 60, y: 45))
    }

    @Test("inset shrinks every side and never goes negative")
    func inset() {
        #expect(rect.insetBy(5) == Rect(x: 15, y: 25, width: 90, height: 40))
        #expect(rect.insetBy(100).size == .zero)
    }

    @Test("intersection ignores touching edges")
    func intersects() {
        #expect(rect.intersects(Rect(x: 100, y: 60, width: 50, height: 50)))
        #expect(!rect.intersects(Rect(x: 110, y: 20, width: 50, height: 50)))
        #expect(!rect.intersects(Rect(x: 10, y: 70, width: 100, height: 10)))
    }

    @Test("closeness tolerates rounding")
    func isClose() {
        #expect(rect.isClose(to: Rect(x: 10.5, y: 19.5, width: 100.9, height: 50)))
        #expect(!rect.isClose(to: Rect(x: 12, y: 20, width: 100, height: 50)))
        #expect(!rect.isClose(to: Rect(x: 10, y: 20, width: 100, height: 50), tolerance: -1))
    }

    @Test("descriptions are compact")
    func descriptions() {
        #expect(rect.description == "(10, 20) 100x50")
        #expect(Rect(x: 0.5, y: 0, width: 1, height: 1).description == "(0.5, 0) 1x1")
    }

    @Test("tileable means standard, visible, not fullscreen")
    func tileable() {
        let app = AppInfo(pid: 1, bundleID: nil, name: "App")
        var window = WindowInfo(id: WindowID(1), app: app, frame: rect)
        #expect(window.isTileable)
        window.isMinimized = true
        #expect(!window.isTileable)
        window.isMinimized = false
        window.isFullscreen = true
        #expect(!window.isTileable)
        window.isFullscreen = false
        window.kind = .dialog
        #expect(!window.isTileable)
    }
}
