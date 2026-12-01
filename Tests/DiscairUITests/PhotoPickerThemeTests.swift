import AppKit
import DiscairLibrarian
import SwiftUI
import Testing
@testable import DiscairUI

@MainActor
@Suite(.serialized)
struct PhotoPickerThemeTests {
    @Test func artistPhotoPickerHasVisibleTextAndButtonsInDayThemeUnderWhiteParent() throws {
        let previous = CUPalette.current
        CUPalette.current = .day
        defer { CUPalette.current = previous }

        let view = ArtistPhotoPickerSheet(artistName: "Santana")
            .foregroundStyle(CU.onMedia)
            .environment(\.colorScheme, .light)

        let darkPixels = try countDarkPixels(rendering: view)
        #expect(darkPixels > 500, "Expected dark text and controls on Day background, got \(darkPixels) dark pixels")
    }

    @Test func editionPickerHasVisibleTextAndButtonsInDayThemeUnderWhiteParent() throws {
        let previous = CUPalette.current
        CUPalette.current = .day
        defer { CUPalette.current = previous }

        let editions = [
            ArtworkPicture(imageID: 1, edition: "1999 US CD"),
            ArtworkPicture(imageID: 2, edition: "2001 JP CD"),
        ]
        let view = EditionPickerSheet(albumID: "alb-1", rgid: "rg-1", editions: editions)
            .foregroundStyle(CU.onMedia)
            .environment(\.colorScheme, .light)

        let darkPixels = try countDarkPixels(rendering: view)
        #expect(darkPixels > 500, "Expected dark text and controls on Day background, got \(darkPixels) dark pixels")
    }

    private func countDarkPixels<V: View>(rendering view: V) throws -> Int {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        let cgImage = try #require(renderer.cgImage)
        let width = cgImage.width
        let height = cgImage.height
        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try #require(CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        var dark = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2]), a = Int(pixels[i + 3])
            if a > 200 && (r + g + b) < 420 {
                dark += 1
            }
        }
        return dark
    }
}
