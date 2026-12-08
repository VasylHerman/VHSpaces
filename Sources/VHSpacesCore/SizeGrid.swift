/// The sizes a window takes when they come in steps, like a terminal's character cells: `base`
/// plus whole steps along each axis. A step of 0 means any size along that axis.
struct SizeGrid: Hashable, Sendable {
    var base: Size
    var step: Size

    /// Learned from two sizes the window took, one step apart along the axes where `smaller` is
    /// smaller; the other axes keep the steps of `old`.
    init(bigger: Size, smaller: Size, old: SizeGrid? = nil) {
        base = smaller
        step = Size(
            width: bigger.width - smaller.width > 1 ? bigger.width - smaller.width : old?.step.width ?? 0,
            height: bigger.height - smaller.height > 1
                ? bigger.height - smaller.height : old?.step.height ?? 0)
    }

    /// The largest size on the grid that is no bigger than `size`, at least one step.
    func fitting(_ size: Size) -> Size {
        func fit(_ length: Double, base: Double, step: Double) -> Double {
            guard step > 1 else { return length }
            let fitted = base + ((length - base) / step).rounded(.down) * step
            return fitted >= step ? fitted : length
        }
        return Size(
            width: fit(size.width, base: base.width, step: step.width),
            height: fit(size.height, base: base.height, step: step.height))
    }
}
