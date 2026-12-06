import DiscairCore
import DiscairLibrarian
@testable import DiscairUI
import Foundation
import Testing

@Suite("Album credits and dossier details")
struct AlbumCreditsDossierTests {

    private final class StubTransport: HTTPTransport, @unchecked Sendable {
        var requests: [URLRequest] = []
        let handler: (URLRequest) throws -> (Data, HTTPURLResponse)

        init(_ handler: @escaping (URLRequest) throws -> (Data, HTTPURLResponse)) {
            self.handler = handler
        }

        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            requests.append(request)
            return try handler(request)
        }

        func stream(_ request: URLRequest) async throws -> (AsyncThrowingStream<ServerSentEvent, Error>, HTTPURLResponse) {
            fatalError("unused")
        }
    }

    private static let sampleDossierJSON = """
    {
      "album": {"mbid": "rel-1", "canonical_name": "Kind of Blue", "type": "release", "owned": true},
      "release_group": {"mbid": "rg-1", "canonical_name": "Kind of Blue", "type": "release_group", "owned": true},
      "release_family": {
        "editions": [
          {
            "release": {"mbid": "rel-1", "title": "Kind of Blue", "owned": true},
            "date": "1959-08-17",
            "country": "US",
            "status": "Official",
            "track_count": 5,
            "facts_source": "musicbrainz_dump",
            "formats": "12\\" Vinyl",
            "catalogue": [{"label": {"mbid": "lbl-1", "name": "Columbia"}, "catalogue_number": "CL 1355", "source": "musicbrainz_dump"}],
            "labels": ["Columbia"],
            "relation": "same_group"
          },
          {
            "release": {"mbid": "rel-2", "title": "Kind of Blue (Legacy)", "owned": false},
            "date": "1997",
            "country": "US",
            "status": "Official",
            "track_count": 6,
            "facts_source": "musicbrainz_dump",
            "formats": "CD",
            "catalogue": [{"label": {"mbid": "lbl-1", "name": "Columbia"}, "catalogue_number": "CK 64935", "source": "musicbrainz_dump"}],
            "labels": ["Columbia"],
            "relation": "same_group"
          }
        ]
      },
      "tracks": [{"position": "1", "title": "So What", "recording_mbid": "rec-1"}],
      "people": [
        {
          "entity": {"mbid": "art-1", "canonical_name": "John Coltrane", "type": "person", "owned": true},
          "credits": [
            {"relation": "instrument", "role": "tenor saxophone", "scope": "recording", "track": "So What", "valid_from": "1959-03-02", "source": "musicbrainz_dump", "evidence_class": "stated", "match_quality": "exact"}
          ]
        },
        {
          "entity": {"mbid": "art-2", "canonical_name": "Teo Macero", "type": "person", "owned": false},
          "credits": [
            {"relation": "producer", "role": null, "scope": "album", "track": null, "source": "musicbrainz_dump", "evidence_class": "stated", "match_quality": "exact"}
          ]
        }
      ],
      "labels": [
        {
          "entity": {"mbid": "lbl-1", "canonical_name": "Columbia", "type": "label", "owned": false},
          "credits": [{"relation": "released_on", "source": "musicbrainz_dump", "evidence_class": "stated", "match_quality": "exact"}]
        }
      ],
      "recording_places": [
        {
          "entity": {"mbid": "plc-1", "canonical_name": "Columbia 30th Street Studio", "type": "place", "owned": false},
          "relation": "recorded_at",
          "role": null,
          "track": "So What",
          "valid_from": "1959-03-02",
          "valid_to": "1959-04-22",
          "source": "musicbrainz_dump",
          "evidence_class": "stated",
          "match_quality": "exact"
        }
      ],
      "credits_truncated": false,
      "sources": {"musicbrainz_dump": {"coverage": "loaded", "dump_timestamp": "2026-12-01"}},
      "not_loaded": ["cover_art_variants"]
    }
    """

    @Test("Decodes full album dossier including recording places, formats, and catalogue numbers")
    func decodesFullDossier() throws {
        let data = Data(Self.sampleDossierJSON.utf8)
        let album = try JSONDecoder().decode(KnowledgeAlbum.self, from: data)
        #expect(album.people.count == 2)
        #expect(album.recordingPlaces.count == 1)
        #expect(album.recordingPlaces[0].entity.name == "Columbia 30th Street Studio")
        #expect(album.recordingPlaces[0].track == "So What")
        #expect(album.editions.count == 2)
        #expect(album.editions[0].formats == "12\" Vinyl")
        #expect(album.editions[0].catalogue.first?.catalogueNumber == "CL 1355")
        #expect(album.sources["musicbrainz_dump"]?.coverage == "loaded")
    }

    @Test("Builds role groups with track attribution, recording places, labels, and editions")
    @MainActor
    func buildsStructuredDossierModels() throws {
        let album = try JSONDecoder().decode(KnowledgeAlbum.self, from: Data(Self.sampleDossierJSON.utf8))
        let groups = ExtendedCredits.groups(album.people)
        #expect(groups.count == 2)
        let sax = try #require(groups.first { $0.role == "Tenor saxophone" })
        #expect(sax.people.count == 1)
        #expect(sax.people[0].name == "John Coltrane")
        #expect(sax.people[0].owned == true)
        #expect(sax.people[0].tracks == ["So What"])
        #expect(sax.people[0].dates == "1959-03-02")
        #expect(CupertinoAlbumSpread.personDisplay(sax.people[0]) == "John Coltrane (So What · 1959-03-02)")

        let places = ExtendedCredits.recordingPlaces(album.recordingPlaces)
        #expect(places.count == 1)
        #expect(places[0].relation == "Recorded at")
        #expect(places[0].dates == "1959-03-02–1959-04-22")
        #expect(CupertinoAlbumSpread.placeLine(places[0]) == "Columbia 30th Street Studio (1959-03-02–1959-04-22) — So What")

        let labels = ExtendedCredits.labels(album.labels, editions: album.editions)
        #expect(labels.count == 1)
        #expect(labels[0].name == "Columbia")
        #expect(labels[0].catalogueNumbers == ["CL 1355", "CK 64935"])

        let editions = ExtendedCredits.editions(album.editions)
        #expect(editions.count == 2)
        #expect(editions[0].owned == true)
        #expect(editions[0].summary.contains("12\" Vinyl"))
        #expect(editions[0].summary.contains("CL 1355"))
    }

    @Test("AlbumCreditsModel queries by navidrome_id first and falls back to release_group")
    @MainActor
    func loadsByNavidromeIDWithFallback() async throws {
        let transport = StubTransport { req in
            let url = req.url!.absoluteString
            if url.contains("navidrome_id=alb-42") {
                return (Data(), HTTPURLResponse(url: req.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!)
            }
            return (Data(Self.sampleDossierJSON.utf8), HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let client = try LibrarianClient(baseURL: URL(string: "https://librarian.example")!, credential: Credential(username: "u", password: "p"), transport: transport)
        let model = AlbumCreditsModel()
        await model.load(navidromeID: "alb-42", rgid: "rg-1", librarian: client)

        #expect(transport.requests.count == 2)
        #expect(transport.requests[0].url?.query == "navidrome_id=alb-42")
        #expect(transport.requests[1].url?.query == "mbid=rg-1&type=release_group")
        #expect(model.groups.count == 2)
        #expect(model.recordingPlaces.count == 1)
        #expect(model.labels.count == 1)
        #expect(model.editions.count == 2)
        #expect(model.hasDetails == true)
    }
}
