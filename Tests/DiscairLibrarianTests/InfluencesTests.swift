import Foundation
import Testing
@testable import DiscairLibrarian

@Suite("Artist influences DTOs and path kind")
struct InfluencesTests {
    @Test("Decodes ArtistInfluencesSection")
    func decodesArtistInfluencesSection() throws {
        let json = """
        {
          "available": true,
          "complete": true,
          "reason": null,
          "influenced_by": [
            {"id": 2, "mbid": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb", "name": "Talking Heads", "owned": false, "source": "wikidata", "source_url": "https://www.wikidata.org/wiki/Q44190#P737"}
          ],
          "influenced": [
            {"id": 4, "mbid": "dddddddd-dddd-dddd-dddd-dddddddddddd", "name": "Alt-J", "owned": true, "source": "wikidata", "source_url": null}
          ]
        }
        """
        let section = try JSONDecoder().decode(ArtistInfluencesSection.self, from: Data(json.utf8))
        #expect(section.available == true)
        #expect(section.influencedBy.map(\.name) == ["Talking Heads"])
        #expect(section.influencedBy.first?.owned == false)
        #expect(section.influenced.map(\.name) == ["Alt-J"])
        #expect(section.influenced.first?.owned == true)
    }

    @Test("Decodes MissingRootsResponse")
    func decodesMissingRootsResponse() throws {
        let json = """
        {
          "cards": [
            {
              "kind": "missing_roots",
              "key": "missing_roots:bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
              "entity_id": 2,
              "mbid": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
              "name": "Talking Heads",
              "count": 2,
              "summary": "Influenced 2 artists in your library",
              "influenced_owned": [
                {"id": 1, "mbid": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", "name": "Radiohead", "source_url": null},
                {"id": 3, "mbid": "cccccccc-cccc-cccc-cccc-cccccccccccc", "name": "LCD Soundsystem", "source_url": null}
              ]
            }
          ],
          "total": 1
        }
        """
        let response = try JSONDecoder().decode(MissingRootsResponse.self, from: Data(json.utf8))
        #expect(response.total == 1)
        #expect(response.cards.first?.name == "Talking Heads")
        #expect(response.cards.first?.influencedOwned.map(\.name) == ["Radiohead", "LCD Soundsystem"])
    }

    @Test("PathKind includes influence_path")
    func pathKindIncludesInfluencePath() {
        #expect(PathKind.influencePath.rawValue == "influence_path")
        #expect(PathKind.allCases.contains(.influencePath))
    }
}
