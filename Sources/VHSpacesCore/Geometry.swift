// Geometry types for Core, so Core does not depend on CoreGraphics or AppKit.
//
// Coordinates follow the Accessibility API: global screen space, origin at the top-left corner
// of the main display, y grows downwards. The app layer converts from AppKit's bottom-left
// coordinates where needed.

public struct Point: Hashable, Sendable, Codable, CustomStringConvertible {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Point(x: 0, y: 0)

    public var description: String { "(\(x.compact), \(y.compact))" }
}

public struct Size: Hashable, Sendable, Codable, CustomStringConvertible {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }

    public static let zero = Size(width: 0, height: 0)

    public var description: String { "\(width.compact)x\(height.compact)" }
}

public struct Rect: Hashable, Sendable, Codable, CustomStringConvertible {
    public var origin: Point
    public var size: Size

    public init(origin: Point, size: Size) {
        self.origin = origin
        self.size = size
    }

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.init(origin: Point(x: x, y: y), size: Size(width: width, height: height))
    }

    public static let zero = Rect(origin: .zero, size: .zero)

    public var minX: Double { origin.x }
    public var minY: Double { origin.y }
    public var maxX: Double { origin.x + size.width }
    public var maxY: Double { origin.y + size.height }
    public var midX: Double { origin.x + size.width / 2 }
    public var midY: Double { origin.y + size.height / 2 }
    public var width: Double { size.width }
    public var height: Double { size.height }
    public var center: Point { Point(x: midX, y: midY) }

    /// The rect shrunk by `amount` on every side. Never returns a negative size.
    public func insetBy(_ amount: Double) -> Rect {
        Rect(
            x: origin.x + amount,
            y: origin.y + amount,
            width: max(0, size.width - 2 * amount),
            height: max(0, size.height - 2 * amount)
        )
    }

    public var area: Double { width * height }

    /// Whether the point is inside the rect: the top and left edges count, the others do not.
    public func contains(_ point: Point) -> Bool {
        minX <= point.x && point.x < maxX && minY <= point.y && point.y < maxY
    }

    /// How far the point is from the rect, 0 inside it.
    public func distance(to point: Point) -> Double {
        let dx = max(minX - point.x, 0, point.x - maxX)
        let dy = max(minY - point.y, 0, point.y - maxY)
        return (dx * dx + dy * dy).squareRoot()
    }

    /// Whether the two rects share any area. Touching edges do not count.
    public func intersects(_ other: Rect) -> Bool {
        minX < other.maxX && other.minX < maxX && minY < other.maxY && other.minY < maxY
    }

    /// The area both rects share; nil if they do not overlap.
    public func intersection(_ other: Rect) -> Rect? {
        guard intersects(other) else { return nil }
        let x = max(minX, other.minX)
        let y = max(minY, other.minY)
        return Rect(x: x, y: y, width: min(maxX, other.maxX) - x, height: min(maxY, other.maxY) - y)
    }

    /// Whether every edge of `other` is within `tolerance` points of this rect.
    /// Apps report frames rounded, so exact comparison would cause needless frame writes.
    public func isClose(to other: Rect, tolerance: Double = 1) -> Bool {
        abs(minX - other.minX) <= tolerance && abs(minY - other.minY) <= tolerance
            && abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }

    public var description: String { "\(origin) \(size)" }
}

extension Double {
    /// `12` instead of `12.0`, for readable logs and test failures.
    fileprivate var compact: String {
        rounded() == self ? String(Int(self)) : String(self)
    }
}
