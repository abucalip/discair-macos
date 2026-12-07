import AppKit
import DiscairLibrarian
@testable import DiscairUI
import Foundation
import SwiftUI
import Testing

@Suite("Artist and edition identity UI helpers")
@MainActor
struct ArtistEditionIdentityUITests {
    @Test func bioLanguageSortingAndRTLDirection() {
        #expect(ArtistBio.sortedLanguages(["am", "ar", "en", "fr"]) == ["en", "fr", "ar", "am"])
        #expect(ArtistBio.isRightToLeft("ar") == true)
        #expect(ArtistBio.isRightToLeft("en") == false)
        #expect(ArtistBio.formattedSource("wikidata") == "Wikipedia")
        #expect(ArtistBio.formattedSource("apple_music") == "Apple Music")
    }

    @Test func discogsIDValidationRejectsZeroAndNonDigits() {
        #expect(ArtistIdentitySheet.isValidDiscogsID("12345") == true)
        #expect(ArtistIdentitySheet.isValidDiscogsID("0123") == false)
        #expect(ArtistIdentitySheet.isValidDiscogsID("abc") == false)
        #expect(ArtistIdentitySheet.isValidDiscogsID("") == false)
    }

    @Test func providerIDsOrderAndBuildExternalLinks() {
        let rows = ArtistIdentitySheet.formattedProviderIDs([
            "discogs": ["12345"],
            "qid": ["Q46909"],
            "mbid": ["11111111-1111-4111-8111-111111111111"],
        ])
        #expect(rows.map(\.label) == ["Wikidata", "MusicBrainz", "Discogs"])
        #expect(rows[0].url?.absoluteString == "https://www.wikidata.org/wiki/Q46909")
        #expect(rows[2].url?.absoluteString == "https://www.discogs.com/artist/12345")
    }

    @Test func trackSubtitleSummarizesCreditsWithoutWorkTitle() {
        let work = MusicWork(
            mbid: "55555555-5555-4555-8555-555555555555",
            title: "Enta Omri",
            credits: [
                WorkCredit(role: "composer", name: "Mohammed Abdel Wahab"),
                WorkCredit(role: "lyricist", name: "Ahmad Shafik Kamel"),
            ]
        )
        let titleOnlyWork = MusicWork(
            mbid: "66666666-6666-4666-8666-666666666666",
            title: "Bike",
            credits: []
        )
        let edition = EditionIdentity(
            status: "confirmed",
            recordings: [
                "song-1": RecordingIdentity(
                    recordingMBID: "44444444-4444-4444-8444-444444444444",
                    evidence: "acoustid_isrc",
                    works: [work]
                ),
                "song-2": RecordingIdentity(
                    recordingMBID: "77777777-7777-4777-8777-777777777777",
                    evidence: "tagged_recording",
                    works: [titleOnlyWork]
                ),
            ]
        )
        #expect(
            AlbumEditionFormatter.trackSubtitle(for: "song-1", in: edition)
                == "Composer: Mohammed Abdel Wahab · Lyricist: Ahmad Shafik Kamel"
        )
        #expect(AlbumEditionFormatter.trackSubtitle(for: "song-2", in: edition) == nil)
        #expect(AlbumEditionFormatter.trackSubtitle(for: "missing", in: edition) == nil)
        #expect(AlbumEditionFormatter.evidenceLabel("acoustid_isrc") == "Fingerprint & ISRC")
    }

    @Test func relatedModelStoresAndClearsIdentityMetadata() {
        let model = RelatedModel()
        let artistMeta = ArtistIdentityMetadata(canonicalID: "ar-1", navidromeIDs: ["ar-1", "ar-2"])
        let editionMeta = EditionIdentity(status: "confirmed", releaseMBID: "rel-1")
        model.showIdentity(artist: artistMeta, edition: editionMeta)
        #expect(model.artistIdentity?.navidromeIDs == ["ar-1", "ar-2"])
        #expect(model.editionIdentity?.isConfirmed == true)

        model.clear()
        #expect(model.artistIdentity == nil)
        #expect(model.editionIdentity == nil)
    }

    @Test func identitySheetRendersVisibleNeighborNamesOnDayPalette() throws {
        let previous = CUPalette.current
        CUPalette.current = .day
        defer { CUPalette.current = previous }

        let state = AppState()
        state.related.showIdentity(
            artist: ArtistIdentityMetadata(
                canonicalID: "ar-1",
                navidromeIDs: ["ar-1"],
                neighbors: [
                    ArtistNeighbor(source: "musicbrainz", kind: "label", remoteID: "n-1", name: "Blue Note Records", role: "Label"),
                    ArtistNeighbor(source: "musicbrainz", kind: "artist", remoteID: "n-2", name: "Rudy Van Gelder", role: "Engineer"),
                ]
            ),
            edition: nil
        )

        // Present inside a white-foreground container to mirror CupertinoArtist's hero banner.
        let renderer = ImageRenderer(
            content: ArtistIdentitySheet(state: state)
                .foregroundStyle(CU.onMedia)
                .environment(\.colorScheme, .light)
        )
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let bitmap = NSBitmapImageRep(cgImage: image)

        var darkPixels = 0
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if color.redComponent < 0.2 && color.greenComponent < 0.2 && color.blueComponent < 0.2 {
                    darkPixels += 1
                }
            }
        }
        #expect(darkPixels > 100, "Day palette text in ArtistIdentitySheet must render dark, not inherited white")
    }

    @Test func exploreFurtherGroupsCategoriesInDeterministicTabOrder() {
        let links = [
            ArtistContextLink(id: "the_quietus", title: "The Quietus", category: "editorial", region: "global", url: URL(string: "https://thequietus.com/tag/miles-davis/"), description: "Criticism."),
            ArtistContextLink(id: "genius", title: "Genius", category: "database", region: "global", url: URL(string: "https://genius.com/artists/Miles-Davis"), description: "Lyrics."),
            ArtistContextLink(id: "britannica", title: "Encyclopædia Britannica", category: "encyclopedia", region: "global", url: URL(string: "https://www.britannica.com/biography/Miles-Davis"), description: "Bio."),
            ArtistContextLink(id: "radio_france", title: "Radio France", category: "archive", region: "global", url: URL(string: "https://www.radiofrance.fr/personnes/miles-davis"), description: "Broadcasts."),
            ArtistContextLink(id: "invalid", title: "Broken", category: "archive", region: "global", url: nil, description: "Ignored."),
        ]
        let tabs = ArtistContextLinksSection.groupedTabs(for: links)
        #expect(tabs.map(\.category) == ["archive", "encyclopedia", "database", "editorial"])
        #expect(tabs.map(\.title) == ["Archives & Broadcasts", "Encyclopedias", "Databases", "Criticism & Press"])
        #expect(tabs[0].links.map(\.id) == ["radio_france"])
        #expect(ArtistContextLinksSection.categoryLabel("encyclopedia") == "Encyclopedia")
        #expect(ArtistContextLinksSection.categoryLabel("database") == "Database")
        #expect(ArtistContextLinksSection.categoryLabel("editorial") == "Press")
    }
}
