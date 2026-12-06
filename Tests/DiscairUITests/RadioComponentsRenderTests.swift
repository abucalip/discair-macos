import AppKit
import DiscairAudio
import DiscairLibrarian
import SwiftUI
import Testing
@testable import DiscairUI

@MainActor
struct RadioComponentsRenderTests {
    @Test(arguments: AppearanceMode.allCases)
    func rendersSharedRadioComponents(_ mode: AppearanceMode) throws {
        let previous = CUPalette.current
        let night = mode == .night
        CUPalette.current = night ? .night : .day
        defer { CUPalette.current = previous }

        let renderer = ImageRenderer(content: sample
            .padding(24)
            .frame(width: 680, alignment: .leading)
            .background(CU.content)
            .environment(\.colorScheme, night ? .dark : .light))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let bitmap = NSBitmapImageRep(cgImage: image)

        #expect(contains(CU.accentRGB, in: bitmap), "Playing artwork must use the accent outline")
        #expect(contains(CU.accentTintRGB, in: bitmap), "The playing row must use the accent tint")
        #expect(contains(CU.bgFillRGB, in: bitmap), "Inactive artwork and chips must use a neutral fill")

        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["DISCAIR_SCREENSHOT_DIR"] ?? NSTemporaryDirectory())
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try png.write(to: directory.appendingPathComponent("radio-components-\(night ? "night" : "day").png"))
    }

    @Test func rendersLiveArtworkCardAndFormatsStreamInfo() throws {
        let info = LiveStreamInfo.from(contentType: "audio/aacp", icyBitrate: "192")
        #expect(info.displayLabel == "AAC · 192 kbps")
        #expect(LiveStreamInfo.from(contentType: "audio/mpeg", icyBitrate: nil).displayLabel == "MP3")
        #expect(LiveStreamInfo.from(contentType: nil, icyBitrate: "128").displayLabel == "128 kbps")
        #expect(LiveStreamInfo.from(contentType: nil, icyBitrate: nil).displayLabel == nil)

        let ella = station("ella", "Ella Radio - Afro Jazz")
        let card = HStack(spacing: 16) {
            RadioLiveArtworkCard(
                station: ella,
                coverPath: nil,
                streamQuality: info.displayLabel,
                compact: false,
                side: 216,
                radiusFraction: CU.sidebarRadius / CU.Shell.sidebarWidth,
                downloadState: .ready,
                artistName: "Kevin Hays",
                hasSong: true,
                onDownload: {},
                onOpenArtist: {},
                onOpenAlbum: {},
                forceHover: false
            )
            RadioLiveArtworkCard(
                station: ella,
                coverPath: nil,
                streamQuality: info.displayLabel,
                compact: false,
                side: 216,
                radiusFraction: CU.sidebarRadius / CU.Shell.sidebarWidth,
                downloadState: .ready,
                artistName: "Kevin Hays",
                hasSong: true,
                onDownload: {},
                onOpenArtist: {},
                onOpenAlbum: {},
                forceHover: true
            )
        }
        .padding(16)
        .background(CU.content)

        let renderer = ImageRenderer(content: card)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        #expect(image.width > 400)
        #expect(image.height > 200)
    }

    private var sample: some View {
        let fip = station("fip", "FIP Groove")
        let kexp = station("kexp", "KEXP Seattle")
        return VStack(alignment: .leading, spacing: CU.Space.m) {
            HStack(spacing: 6) {
                Button {} label: { RadioQuietChip(selected: true) { Text("All") } }
                Button {} label: { RadioQuietChip { Text("Favourites") } }
                Button {} label: { RadioQuietChip { Text("Hip-hop and Soul") } }
                Spacer()
                Button {} label: { RadioQuietChip { Label("Add", systemImage: "plus") } }
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: CU.Space.s) {
                RadioSectionLabel("Favourites")
                HStack(alignment: .top, spacing: 18) {
                    RadioArtworkTile(station: kexp, lastPlayed: "Yesterday", isPlaying: false, play: {})
                    RadioArtworkTile(station: fip, lastPlayed: "Today 20:25", isPlaying: true, play: {})
                }
                .frame(width: 258)
            }

            VStack(alignment: .leading, spacing: CU.Space.s) {
                RadioSectionLabel("All stations")
                VStack(spacing: 0) {
                    RadioCompactStationRow(name: "Ella Radio – Afro Jazz", detail: "Jazz", trailingDetail: "Today 17:52", select: {}) {
                        StationLogo(station: station("ella", "Ella Radio – Afro Jazz"), size: 32, radiusFraction: 6.0 / 32)
                    } accessory: {
                        Button {} label: {
                            Image(systemName: "star").foregroundStyle(CU.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Add Ella Radio to Favourites")
                    }
                    RadioCompactStationRow(name: fip.name, detail: "Groove", trailingDetail: "Today 20:25", isPlaying: true, select: {}) {
                        StationLogo(station: fip, size: 32, radiusFraction: 6.0 / 32)
                    } accessory: {
                        Button {} label: {
                            Image(systemName: "star.fill").foregroundStyle(CU.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove FIP Groove from Favourites")
                    }
                }
            }
        }
    }

    private func station(_ id: String, _ name: String) -> RadioStation {
        RadioStation(id: id, name: name, proxied: false, playableURL: "", favourite: true)
    }

    private func contains(_ token: CURGB, in bitmap: NSBitmapImageRep) -> Bool {
        let channels = [16, 8, 0].map { CGFloat((token.hex >> $0) & 255) / 255 }
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
                // Compare the renderer's sRGB samples directly, avoiding AppKit's calibrated RGB conversion.
                guard let color = bitmap.colorAt(x: x, y: y) else { continue }
                if abs(color.redComponent - channels[0]) < 0.01,
                   abs(color.greenComponent - channels[1]) < 0.01,
                   abs(color.blueComponent - channels[2]) < 0.01 {
                    return true
                }
            }
        }
        return false
    }
}
