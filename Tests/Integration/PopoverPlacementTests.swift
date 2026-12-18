import CoreGraphics

@main
struct PopoverPlacementTests {
    static func main() {
        let window = CGRect(x: 1200, y: 1175, width: 374, height: 312)
        let menuBarBottom: CGFloat = 1410
        let aligned = CGPoint(x: 1200, y: 1096)

        func corrected(_ frame: CGRect) -> CGPoint? {
            PopoverPlacement.correctedOrigin(
                for: frame, menuBarBottom: menuBarBottom, visibleScreenTop: menuBarBottom
            )
        }

        precondition(corrected(window) == aligned, "An off-screen header must move below the menu bar")
        precondition(corrected(window.offsetBy(dx: 0, dy: -100)) == aligned, "Close a large vertical gap")
        precondition(corrected(CGRect(origin: aligned, size: window.size)) == nil, "Repeated window notifications must not move it again")
        precondition(corrected(window.offsetBy(dx: 0, dy: -85)) == nil, "Keep valid AppKit spacing")

        let secondary = CGRect(x: -800, y: 120, width: 374, height: 312)
        precondition(PopoverPlacement.correctedOrigin(
            for: secondary, menuBarBottom: 420, visibleScreenTop: 400
        ) == CGPoint(x: -800, y: 86), "Use the visible top of the display containing the icon")
        print("Passed five popover placement checks.")
    }
}
