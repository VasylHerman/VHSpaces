import Testing
import VHSpacesCore
import VHSpacesTestSupport

/// Deterministic random numbers, so a failing run can be reproduced from its seed.
private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite("Tree properties")
struct TreePropertyTests {
    /// Random insert / remove / toggle / move / wrap steps on one workspace.
    private func randomSteps(seed: UInt64, steps: Int, check: (Workspace, String) -> Void) {
        var rng = SplitMix64(state: seed)
        let workspace = Workspace(name: "1")
        var nextID: UInt32 = 1
        for step in 0..<steps {
            let windows = workspace.windowIDs
            let pick = windows.randomElement(using: &rng)
            var action = ""
            switch Int.random(in: 0..<10, using: &rng) {
            case 0..<4:
                workspace.insert(WindowID(nextID), after: pick)
                action = "insert \(nextID) after \(pick.map(\.description) ?? "-")"
                nextID += 1
            case 4..<6:
                if let pick { workspace.remove(pick) }
                action = "remove \(pick.map(\.description) ?? "-")"
            case 6:
                if let pick { workspace.toggleOrientation(around: pick) }
                action = "toggle around \(pick.map(\.description) ?? "-")"
            case 7..<9:
                if let pick, let node = workspace.node(of: pick),
                    let other = windows.randomElement(using: &rng),
                    let target = workspace.node(of: other)?.parent
                {
                    let position = Int.random(in: 0...target.children.count, using: &rng)
                    workspace.move(node, into: target, at: position)
                    action = "move \(pick) next to \(other) at \(position)"
                }
            default:
                if let pick, let parent = workspace.node(of: pick)?.parent, parent.children.count > 2 {
                    let start = Int.random(in: 0..<(parent.children.count - 1), using: &rng)
                    let nodes = Array(parent.children[start...(start + 1)])
                    workspace.wrap(nodes, in: parent.orientation.opposite)
                    action = "wrap 2 at \(start)"
                }
            }
            check(workspace, "seed \(seed) step \(step) \(action): \(workspace.notation)")
        }
    }

    @Test("the tree stays normalized after any sequence of changes", arguments: 1...50)
    func invariants(seed: UInt64) {
        randomSteps(seed: seed, steps: 200) { workspace, context in
            #expect(workspace.invariantViolations().isEmpty, "\(context)")
        }
    }

    @Test("layout fills the area exactly, without overlaps", arguments: 1...30)
    func layoutFills(seed: UInt64) {
        let area = Rect(x: 0, y: 25, width: 1512, height: 957)
        randomSteps(seed: seed, steps: 60) { workspace, context in
            let frames = workspace.layout(in: area)
            #expect(frames.count == workspace.windowIDs.count, "\(context)")
            let rects = Array(frames.values)
            let total = rects.reduce(0) { $0 + $1.width * $1.height }
            if !rects.isEmpty {
                #expect(total == area.width * area.height, "\(context)")
            }
            for (i, a) in rects.enumerated() {
                #expect(
                    a.minX >= area.minX && a.maxX <= area.maxX && a.minY >= area.minY && a.maxY <= area.maxY,
                    "\(context)")
                for b in rects[(i + 1)...] {
                    #expect(!a.intersects(b), "\(context): \(a) overlaps \(b)")
                }
            }
        }
    }

    @Test(
        "with gaps, windows stay inside the area minus outer gaps and apart by inner gaps", arguments: 1...20)
    func layoutGaps(seed: UInt64) {
        let area = Rect(x: 0, y: 25, width: 1512, height: 957)
        let gaps = Gaps(inner: 8, outer: 12)
        let content = area.insetBy(12)
        randomSteps(seed: seed, steps: 40) { workspace, context in
            let rects = Array(workspace.layout(in: area, gaps: gaps).values)
            for (i, a) in rects.enumerated() {
                #expect(
                    a.minX >= content.minX && a.maxX <= content.maxX && a.minY >= content.minY
                        && a.maxY <= content.maxY, "\(context)")
                for b in rects[(i + 1)...] {
                    #expect(
                        !a.insetBy(-3.99).intersects(b.insetBy(-3.99)), "\(context): \(a) too close to \(b)")
                }
            }
        }
    }
}
