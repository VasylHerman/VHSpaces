import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let screen = Rect(x: 0, y: 25, width: 1440, height: 875)

private func frame(_ frames: [WindowID: Rect], _ id: UInt32) -> Rect? { frames[WindowID(id)] }

@Suite("Layout")
struct LayoutTests {
    @Test("an empty workspace has no frames")
    func empty() {
        #expect(Workspace(name: "1").layout(in: screen).isEmpty)
    }

    @Test("one window fills the screen")
    func single() throws {
        let frames = try Workspace.make("h[1]").layout(in: screen)
        #expect(frames == [WindowID(1): screen])
    }

    @Test("two windows split the width equally")
    func horizontalSplit() throws {
        let frames = try Workspace.make("h[1 2]").layout(in: screen)
        #expect(frame(frames, 1) == Rect(x: 0, y: 25, width: 720, height: 875))
        #expect(frame(frames, 2) == Rect(x: 720, y: 25, width: 720, height: 875))
    }

    @Test("three windows: whole points, the last one takes the remainder")
    func remainder() throws {
        let area = Rect(x: 0, y: 0, width: 1000, height: 600)
        let frames = try Workspace.make("h[1 2 3]").layout(in: area)
        #expect(frame(frames, 1) == Rect(x: 0, y: 0, width: 333, height: 600))
        #expect(frame(frames, 2) == Rect(x: 333, y: 0, width: 333, height: 600))
        #expect(frame(frames, 3) == Rect(x: 666, y: 0, width: 334, height: 600))
    }

    @Test("nested containers split their own area")
    func nested() throws {
        let area = Rect(x: 0, y: 0, width: 1000, height: 600)
        let frames = try Workspace.make("h[1 v[2 3]]").layout(in: area)
        #expect(frame(frames, 1) == Rect(x: 0, y: 0, width: 500, height: 600))
        #expect(frame(frames, 2) == Rect(x: 500, y: 0, width: 500, height: 300))
        #expect(frame(frames, 3) == Rect(x: 500, y: 300, width: 500, height: 300))
    }

    @Test("outer gaps shrink the area, inner gaps separate windows")
    func gaps() throws {
        let area = Rect(x: 0, y: 0, width: 1000, height: 600)
        let frames = try Workspace.make("h[1 v[2 3]]").layout(in: area, gaps: Gaps(inner: 10, outer: 20))
        #expect(frame(frames, 1) == Rect(x: 20, y: 20, width: 475, height: 560))
        #expect(frame(frames, 2) == Rect(x: 505, y: 20, width: 475, height: 275))
        #expect(frame(frames, 3) == Rect(x: 505, y: 305, width: 475, height: 275))
    }

    @Test("negative gaps are treated as zero")
    func negativeGaps() {
        #expect(Gaps(inner: -5, outer: -1) == Gaps.none)
    }

    @Test("fractional screens are rounded to whole points")
    func fractionalArea() throws {
        let area = Rect(x: 0.4, y: 24.6, width: 1000.3, height: 600.2)
        let frames = try Workspace.make("v[1 2]").layout(in: area)
        for rect in frames.values {
            for value in [rect.minX, rect.minY, rect.width, rect.height] {
                #expect(value == value.rounded())
            }
        }
    }
}
