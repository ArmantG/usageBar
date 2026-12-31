import AppKit
import SwiftUI
import Testing
@testable import CodexBar

@MainActor
struct UsageProgressBarStyleTests {
    @Test
    func `segmented is default and only segmented bars leave gaps at each cell boundary`() throws {
        let bar = UsageProgressBar(percent: 100, tint: .blue, accessibilityLabel: "Test")
        #expect(bar.style == .segmented)
        let segmented = try self.bitmap(style: .segmented)
        let smooth = try self.bitmap(style: .smooth)
        #expect(segmented.pixelsHigh == smooth.pixelsHigh)
        #expect(segmented.pixelsWide == smooth.pixelsWide)
        // 20 cells of 10 points and 19 gaps of 1.5 points at 2x scale.
        for index in 0..<19 {
            let gap = index * 23 + 21
            #expect(try self.alpha(segmented, x: gap) < 0.1)
            #expect(try self.alpha(smooth, x: gap) > 0.9)
            #expect(try self.alpha(segmented, x: gap - 10) > 0.9)
        }
    }

    @Test
    func `partial cells preserve one percent increments`() throws {
        let bar = try self.bitmap(style: .segmented, percent: 51)
        let next = try self.bitmap(style: .segmented, percent: 52)
        #expect(try self.alpha(bar, x: 232) > 0.9)
        #expect(try self.alpha(bar, x: 236) < 0.4)
        #expect(try self.alpha(next, x: 236) > 0.9)
    }

    @Test(arguments: UsageProgressBarStyle.allCases)
    func `warning punches workday ticks and pace stripes overlay either style`(_ style: UsageProgressBarStyle) throws {
        let marked = try self.bitmap(style: style, markers: true)
        let plain = try self.bitmap(style: style)
        for position in [12.5, 32.5, 72.5] {
            let x = Int((Double(plain.pixelsWide) * position / 100).rounded())
            let y = plain.pixelsHigh / 2
            let differs = (x - 2...x + 2).contains { offset in
                marked.colorAt(x: offset, y: y) != plain.colorAt(x: offset, y: y)
            }
            #expect(differs)
        }
    }

    private func alpha(_ bitmap: NSBitmapImageRep, x: Int) throws -> CGFloat {
        try #require(bitmap.colorAt(x: x, y: bitmap.pixelsHigh / 2)).alphaComponent
    }

    private func bitmap(
        style: UsageProgressBarStyle,
        percent: Double = 100,
        markers: Bool = false) throws -> NSBitmapImageRep
    {
        let view = UsageProgressBar(
            percent: percent,
            tint: .blue,
            accessibilityLabel: "Test",
            pacePercent: markers ? 72.5 : nil,
            warningMarkerPercents: markers ? [12.5] : [],
            workdayMarkerPercents: markers ? [32.5] : [],
            workdayTickAppearance: .highContrast,
            style: style)
            .frame(width: 228.5)
            .environment(\.displayScale, 2)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        return try NSBitmapImageRep(cgImage: #require(renderer.cgImage))
    }
}
