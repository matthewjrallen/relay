import CoreGraphics

enum PopoverPlacement {
    static func correctedOrigin(
        for frame: CGRect, menuBarBottom: CGFloat, visibleScreenTop: CGFloat
    ) -> CGPoint? {
        let top = min(menuBarBottom, visibleScreenTop) - 2
        let gap = top - frame.maxY
        // Keep native spacing when AppKit places the window just below the bar.
        guard gap < -0.5 || gap > 10 else { return nil }
        return CGPoint(x: frame.minX, y: top - frame.height)
    }
}
