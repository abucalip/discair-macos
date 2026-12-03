import SwiftUI
import Testing
@testable import DiscairUI

struct WaveformBarsTests {
    @Test func heightsUseTrackRelativePeakEmphasis() {
        let bounds = CGRect(x: 0, y: 0, width: 6, height: 100)
        let path = WaveformBars(peaks: [0, 0.4, 0, 0.45, 0, 0.5]).path(in: bounds)
        // Relative peaks of 80%, 90%, and 100% draw at 4.40, 22.88, and 100 points.
        for (x, height): (CGFloat, CGFloat) in [(1, 4.40), (3, 22.88), (5, 100)] {
            let top = bounds.midY - height / 2
            #expect(path.contains(CGPoint(x: x, y: top + 0.1)))
            #expect(!path.contains(CGPoint(x: x, y: top - 0.1)))
        }
    }

    @Test func silenceUsesMinimumBarHeight() {
        let path = WaveformBars(peaks: [0, 0]).path(in: CGRect(x: 0, y: 0, width: 4, height: 100))
        #expect(path.boundingRect.height == 2)
    }
}
