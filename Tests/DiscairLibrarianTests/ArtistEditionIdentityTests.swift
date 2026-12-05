import DiscairCore
@testable import DiscairLibrarian
import Foundation
import Testing

@Suite("Artist and edition identity client")
struct ArtistEditionIdentityTests {
    let base = URL(string: "https://lib.example.ts.net")!
    let cred = Credential(username: "owner", password: "s3cret-pw-1234")

    func client(_ transport: MockTransport) throws -> LibrarianClient {
        try LibrarianClient(baseURL: base, credential: cred, transport: transport)
    }

    @Test func artistPageDecodesUnifiedIdentityLocalizedBiosAndContextLinks() async throws {
        let json = """
        {
          "sections": {
            "artist": {
              "available": true,
              "artist": {
                "id": "ar-1",
                "name": "Oum Kalthoum",
                "canonical_id": "ar-1",
                "canonical_key": "oum kalthoum",
                "navidrome_ids": ["ar-1", "ar-2"],
                "credited_spellings": [
                  {"text": "Oum Kalthoum", "source": "navidrome", "lang": "", "credited_release_id": ""},
                  {"text": "أم كلثوم", "source": "wikidata", "lang": "ar", "credited_release_id": ""},
                  {"text": "Umm Kulthum", "source": "musicbrainz", "lang": "en", "credited_release_id": ""}
                ],
                "provider_ids": {
                  "qid": ["Q46909"],
                  "mbid": ["11111111-1111-4111-8111-111111111111"],
                  "discogs": ["12345"]
                },
                "neighbors": [
                  {"source": "musicbrainz", "kind": "label", "id": "lbl-1", "name": "Sono Cairo", "role": "release label"}
                ],
                "biographies": {
                  "en": {"bio": "Egyptian singer and songwriter.", "url": "https://en.wikipedia.org/wiki/Umm_Kulthum", "source": "wikipedia"},
                  "ar": {"bio": "مطربة وممثلة مصرية.", "url": "https://ar.wikipedia.org/wiki/%D8%A3%D9%85_%D9%83%D9%84%D8%AB%D9%88%D9%85", "source": "wikipedia"}
                },
                "portrait": {
                  "url": "/api/library/artists/ar-1/portrait",
                  "source_url": "https://commons.wikimedia.org/wiki/File:Umm_Kulthum.jpg"
                },
                "context_links": [
                  {
                    "id": "amar",
                    "title": "AMAR Foundation",
                    "category": "archive",
                    "region": "arab",
                    "url": "https://www.amar-foundation.org/",
                    "description": "Historical recordings and essays."
                  }
                ]
              }
            },
            "bio": {
              "available": true,
              "bio": {"text": "Egyptian singer and songwriter.", "source": "wikipedia"}
            },
            "albums": {"items": []},
            "similar": {"items": []},
            "top_songs": {"items": []}
          },
          "done": {"partial": false}
        }
        """
        let transport = MockTransport { _, _ in (200, Data(json.utf8)) }
        let page = try await client(transport).artistPage(name: "Oum Kalthoum", id: "ar-1")

        let id = try #require(page.identity)
        #expect(id.canonicalID == "ar-1")
        #expect(id.canonicalKey == "oum kalthoum")
        #expect(id.navidromeIDs == ["ar-1", "ar-2"])
        #expect(id.alternateSpellings(excluding: "Oum Kalthoum") == ["أم كلثوم", "Umm Kulthum"])
        #expect(id.providerIDs["qid"] == ["Q46909"])
        #expect(id.providerIDs["discogs"] == ["12345"])
        #expect(id.neighbors.first?.name == "Sono Cairo")
        #expect(id.biographies.keys.sorted() == ["ar", "en"])
        #expect(id.portrait?.sourceURL?.absoluteString == "https://commons.wikimedia.org/wiki/File:Umm_Kulthum.jpg")
        #expect(id.contextLinks.count == 1)
        #expect(id.contextLinks[0].title == "AMAR Foundation")
    }

    @Test func albumPageDecodesConfirmedEditionAndWorks() async throws {
        let json = """
        {
          "sections": {
            "album": {
              "available": true,
              "album": {
                "id": "alb-1",
                "name": "Enta Omri",
                "release_group_mbid": "22222222-2222-4222-8222-222222222222",
                "edition_identity": {
                  "status": "confirmed",
                  "release_mbid": "33333333-3333-4333-8333-333333333333",
                  "candidates": [
                    {
                      "release_mbid": "33333333-3333-4333-8333-333333333333",
                      "score": 190,
                      "evidence": {"barcode": 150, "tracklist_durations": 40},
                      "source_url": "https://musicbrainz.org/release/33333333-3333-4333-8333-333333333333"
                    }
                  ],
                  "fields": {
                    "original_release_date": {
                      "value": "1964",
                      "source_url": "https://musicbrainz.org/release-group/22222222-2222-4222-8222-222222222222"
                    },
                    "edition_date": {
                      "value": "1998-05-01",
                      "source_url": "https://musicbrainz.org/release/33333333-3333-4333-8333-333333333333"
                    },
                    "formats": {
                      "value": ["CD"],
                      "source_url": "https://musicbrainz.org/release/33333333-3333-4333-8333-333333333333"
                    },
                    "label_catalog_numbers": {
                      "value": [{"label": "Sono Cairo", "catalog_number": "SC 101"}],
                      "source_url": "https://musicbrainz.org/release/33333333-3333-4333-8333-333333333333"
                    },
                    "barcode": {
                      "value": "0123456789012",
                      "source_url": "https://musicbrainz.org/release/33333333-3333-4333-8333-333333333333"
                    }
                  },
                  "recordings": {
                    "song-1": {
                      "recording_mbid": "44444444-4444-4444-8444-444444444444",
                      "edition_mbid": "33333333-3333-4333-8333-333333333333",
                      "evidence": "acoustid_isrc",
                      "source_url": "https://musicbrainz.org/recording/44444444-4444-4444-8444-444444444444",
                      "works": [
                        {
                          "mbid": "55555555-5555-4555-8555-555555555555",
                          "title": "Enta Omri",
                          "iswcs": ["T-000.000.001-0"],
                          "source_url": "https://musicbrainz.org/work/55555555-5555-4555-8555-555555555555",
                          "credits": [
                            {"role": "composer", "name": "Mohammed Abdel Wahab", "artist_mbid": "66666666-6666-4666-8666-666666666666"}
                          ]
                        }
                      ]
                    }
                  }
                }
              }
            },
            "tracks": {"items": []},
            "similar_artists": {"items": []},
            "similar_albums": {"items": []}
          },
          "done": {"partial": false}
        }
        """
        let transport = MockTransport { _, _ in (200, Data(json.utf8)) }
        let page = try await client(transport).albumPage(artist: "Oum Kalthoum", album: "Enta Omri", id: "alb-1")

        let edition = try #require(page.editionIdentity)
        #expect(edition.isConfirmed)
        #expect(edition.fields.originalReleaseDate?.value == "1964")
        #expect(edition.fields.editionDate?.value == "1998-05-01")
        #expect(edition.fields.formats?.value == ["CD"])
        #expect(edition.fields.labelCatalogNumbers?.value.first?.formatted == "Sono Cairo · SC 101")
        #expect(edition.fields.barcode?.value == "0123456789012")
        #expect(edition.recordings["song-1"]?.evidence == "acoustid_isrc")
        #expect(edition.distinctWorks.first?.title == "Enta Omri")
        #expect(edition.distinctWorks.first?.credits.first?.name == "Mohammed Abdel Wahab")
    }

    @Test func albumPageSSEAppliesEditionIdentity() throws {
        var page = AlbumPageRelated()
        let section = """
        {
          "section": "album",
          "album": {
            "release_group_mbid": "22222222-2222-4222-8222-222222222222",
            "edition_identity": {
              "status": "ambiguous",
              "release_mbid": null,
              "candidates": [
                {"release_mbid": "33333333-3333-4333-8333-333333333333", "score": 40, "evidence": {"tracklist_durations": 40}}
              ],
              "fields": {},
              "recordings": {}
            }
          }
        }
        """
        page.apply(sectionData: Data(section.utf8))
        #expect(page.releaseGroupMBID == "22222222-2222-4222-8222-222222222222")
        #expect(page.editionIdentity?.isConfirmed == false)
        #expect(page.editionIdentity?.candidates.count == 1)
    }

    @Test func setArtistIdentitySendsPutDecision() async throws {
        let response = #"{"artist_id":"ar-1","other_id":"ar-2","action":"same","canonical_id":"ar-1"}"#
        let transport = MockTransport { _, _ in (200, Data(response.utf8)) }
        let result = try await client(transport).setArtistIdentity(
            artistID: "ar-1", otherID: "ar-2", action: .same, canonicalID: "ar-1"
        )
        let req = transport.sent[0]
        #expect(req.httpMethod == "PUT")
        #expect(req.url?.path == "/api/library/artists/ar-1/identity/ar-2")
        let body = try JSONSerialization.jsonObject(with: try #require(req.httpBody)) as? [String: String]
        #expect(body?["action"] == "same")
        #expect(body?["canonical_id"] == "ar-1")
        #expect(result.canonicalID == "ar-1")
    }

    @Test func setArtistDiscogsAnchorSendsPutAndClearsWithNull() async throws {
        let transport = MockTransport { req, _ in
            let body = try JSONSerialization.jsonObject(with: try #require(req.httpBody)) as? [String: Any]
            if body?["discogs_id"] is NSNull {
                return (200, Data(#"{"artist_id":"ar-1","discogs_id":null}"#.utf8))
            }
            return (200, Data(#"{"artist_id":"ar-1","discogs_id":"98765"}"#.utf8))
        }
        let saved = try await client(transport).setArtistDiscogsAnchor(artistID: "ar-1", discogsID: "98765")
        #expect(saved.discogsID == "98765")
        #expect(transport.sent[0].httpMethod == "PUT")
        #expect(transport.sent[0].url?.path == "/api/library/artists/ar-1/discogs-anchor")

        let cleared = try await client(transport).setArtistDiscogsAnchor(artistID: "ar-1", discogsID: nil)
        #expect(cleared.discogsID == nil)
    }
}
