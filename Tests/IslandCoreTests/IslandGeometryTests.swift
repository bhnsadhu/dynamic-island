import Foundation
import CoreGraphics
import Testing
@testable import IslandCore

@Suite struct IslandGeometryTests {
    @Test func notchLeavesCameraSpace() {
        let layout = IslandGeometry(screen: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeAreaTop: 32,
            leftArea: CGRect(x: 0, y: 950, width: 656, height: 32),
            rightArea: CGRect(x: 856, y: 950, width: 656, height: 32))
        #expect(layout.notchWidth == 200)
        #expect(layout.compactSize.width == 320)
        #expect(layout.frame(size: layout.compactSize).maxY == 982)
    }

    @Test func externalDisplayUsesItsOwnCoordinateSpace() {
        let layout = IslandGeometry(screen: CGRect(x: -1920, y: 200, width: 1920, height: 1080),
                                    safeAreaTop: 0, leftArea: nil, rightArea: nil)
        let frame = layout.frame(size: CGSize(width: 440, height: 330))
        #expect(frame.midX == -960)
        #expect(frame.maxY == 1274)
        #expect(layout.notchWidth == 80)
        #expect(layout.contains(CGPoint(x: -960, y: 1200), expanded: true,
                                expandedSize: frame.size))
        #expect(!layout.contains(CGPoint(x: -960, y: 900), expanded: false,
                                 expandedSize: frame.size))
    }
}
