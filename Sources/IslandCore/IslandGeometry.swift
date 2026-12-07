import CoreGraphics

/// Screen coordinates use AppKit's bottom-left origin, including secondary displays.
public struct IslandGeometry: Equatable, Sendable {
    public let screen: CGRect
    public let notchWidth: CGFloat
    public let topInset: CGFloat
    public let compactSize: CGSize
    public let topGap: CGFloat

    public init(screen: CGRect, safeAreaTop: CGFloat, leftArea: CGRect?, rightArea: CGRect?) {
        self.screen = screen
        let gap = if let leftArea, let rightArea {
            rightArea.minX - leftArea.maxX
        } else {
            CGFloat.zero
        }
        let hasNotch = safeAreaTop > 0 && gap > 0
        notchWidth = hasNotch ? gap : 80
        topInset = hasNotch ? safeAreaTop : 0
        compactSize = CGSize(width: min(screen.width, max(232, notchWidth + 120)),
                             height: hasNotch ? max(36, safeAreaTop + 4) : 36)
        topGap = hasNotch ? 0 : 6
    }

    public func frame(size: CGSize) -> CGRect {
        CGRect(x: screen.midX - size.width / 2,
               y: screen.maxY - topGap - size.height,
               width: size.width, height: size.height)
    }

    public func contains(_ point: CGPoint, expanded: Bool, expandedSize: CGSize) -> Bool {
        let size = expanded ? expandedSize : compactSize
        return frame(size: size).contains(point)
    }
}
