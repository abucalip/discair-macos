import DiscairLibrarian
@testable import DiscairUI
import Foundation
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

    @Test func trackSubtitleSummarizesWorkAndCredits() {
        let work = MusicWork(
            mbid: "55555555-5555-4555-8555-555555555555",
            title: "Enta Omri",
            credits: [
                WorkCredit(role: "composer", name: "Mohammed Abdel Wahab"),
                WorkCredit(role: "lyricist", name: "Ahmad Shafik Kamel"),
            ]
        )
        let edition = EditionIdentity(
            status: "confirmed",
            recordings: [
                "song-1": RecordingIdentity(
                    recordingMBID: "44444444-4444-4444-8444-444444444444",
                    evidence: "acoustid_isrc",
                    works: [work]
                )
            ]
        )
        #expect(
            AlbumEditionFormatter.trackSubtitle(for: "song-1", in: edition)
                == "Work: Enta Omri · Composer: Mohammed Abdel Wahab · Lyricist: Ahmad Shafik Kamel"
        )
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
}
