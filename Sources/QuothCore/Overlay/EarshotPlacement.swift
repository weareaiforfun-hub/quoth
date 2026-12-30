import CoreGraphics

/// Where the Earshot window goes. The place the user drags the pill to is the pill's own: a longer message gets more
/// room around that spot, without moving it.
public enum EarshotPlacement {
    /// The window for everything but a longer message.
    public static let size = CGSize(width: 220, height: 44)
    /// Space between a message and the edge of its window, and so the edge of the screen.
    public static let margin = CGSize(width: 8, height: 6)

    /// The pill's window at its saved position: a fraction of the free width, and points above the bottom.
    /// `visible` is the screen without the menu bar and the Dock.
    public static func pill(at saved: [Double]?, in visible: CGRect) -> CGRect {
        let fx = saved?[0] ?? 0.5
        let dy = saved?[1] ?? 12
        let x = visible.minX + (visible.width - size.width) * fx
        let y = visible.minY + min(max(dy, 0), visible.height - size.height)
        return CGRect(origin: CGPoint(x: x.rounded(), y: y.rounded()), size: size)
    }

    /// The position to save for a pill's window that starts here.
    public static func saved(_ origin: CGPoint, in visible: CGRect) -> [Double] {
        [max(0, min(1, (origin.x - visible.minX) / max(1, visible.width - size.width))), origin.y - visible.minY]
    }

    /// The window for a message of this size: around the middle of the pill, moved only as far as it takes to stay on
    /// the screen. A message with more lines grows upwards.
    public static func window(for message: CGSize, around pill: CGRect, in visible: CGRect) -> CGRect {
        let width = min(max(pill.width, message.width.rounded(.up) + 2 * margin.width), visible.width)
        let height = min(max(pill.height, message.height.rounded(.up) + 2 * margin.height), visible.height)
        let x = min(max(pill.midX - width / 2, visible.minX), visible.maxX - width)
        let y = min(pill.minY, visible.maxY - height)
        return CGRect(x: x.rounded(), y: y, width: width, height: height)
    }
}
