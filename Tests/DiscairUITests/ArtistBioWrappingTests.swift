import AppKit
import SwiftUI
import Testing
@testable import DiscairUI

@MainActor
struct ArtistBioWrappingTests {
    private let longParagraph = """
    Santana have featured numerous different musicians in an ever-fluid big band line-up, but the one constant \
    in their four decades at the top is the innovative, visionary Mexican guitarist Carlos Santana, whose blend \
    of Latin rhythms, blues-rock guitar, and jazz-fusion improvisation shaped generations of musicians worldwide \
    and produced landmark albums from Abraxas to Supernatural.
    """

    @Test func collapsedBioKeepsWordWrappingAndTruncatesLastLine() {
        let field = NSTextField(wrappingLabelWithString: "")
        let view = JustifiedText(text: longParagraph, size: 14, lineLimit: 4, alignment: .left)
        view.apply(to: field)

        #expect(field.lineBreakMode == .byWordWrapping)
        #expect(field.usesSingleLineMode == false)
        #expect(field.cell?.wraps == true)
        #expect(field.cell?.isScrollable == false)
        #expect(field.maximumNumberOfLines == 4)
        #expect(field.cell?.truncatesLastVisibleLine == true)

        let bounds = NSRect(x: 0, y: 0, width: ArtistSpacing.columnWidth, height: .greatestFiniteMagnitude)
        let wrappedSize = field.cell?.cellSize(forBounds: bounds) ?? .zero

        // A single line at 14pt is ~17-20pt tall; a wrapped multi-line bio paragraph must be significantly taller
        // and must stay within the artist column width.
        #expect(wrappedSize.width <= ArtistSpacing.columnWidth)
        #expect(wrappedSize.height > 40)
    }

    @Test func expandedBioDisablesLineLimitAndTruncation() {
        let field = NSTextField(wrappingLabelWithString: "")
        let collapsed = JustifiedText(text: longParagraph + " " + longParagraph, size: 14, lineLimit: 4, alignment: .left)
        collapsed.apply(to: field)
        let bounds = NSRect(x: 0, y: 0, width: ArtistSpacing.columnWidth, height: .greatestFiniteMagnitude)
        let collapsedHeight = field.cell?.cellSize(forBounds: bounds).height ?? 0

        let expanded = JustifiedText(text: longParagraph + " " + longParagraph, size: 14, lineLimit: 0, alignment: .left)
        expanded.apply(to: field)

        #expect(field.lineBreakMode == .byWordWrapping)
        #expect(field.cell?.wraps == true)
        #expect(field.maximumNumberOfLines == 0)
        #expect(field.cell?.truncatesLastVisibleLine == false)

        let expandedHeight = field.cell?.cellSize(forBounds: bounds).height ?? 0
        #expect(expandedHeight > collapsedHeight)
    }

    @Test func bioSourceFormatsAppleMusicTag() {
        #expect(ArtistBio.formattedSource("apple_music") == "Apple Music")
        #expect(ArtistBio.formattedSource("APPLE_MUSIC") == "Apple Music")
        #expect(ArtistBio.formattedSource("navidrome") == "navidrome")
    }
}
