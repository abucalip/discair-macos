import DiscairCore
import DiscairLibrarian
import Foundation
import Testing

@Suite struct WorkPageTests {
    @Test func decodesWorkPageWithPoemAndMaqamInfo() throws {
        let json = """
        {
          "work": {
            "id": 42,
            "mbid": "work-mbid-1",
            "canonical_name": "Maqam Rast: Al-Atlal",
            "type": "work"
          },
          "poem": {
            "source": "ar_wikisource",
            "title": "الأطلال",
            "url": "https://ar.wikisource.org/wiki/%D8%A7%D9%84%D8%A3%D8%B7%D9%84%D8%A7%D9%84",
            "author": "إبراهيم ناجي",
            "categories": ["قصائد", "شعر عربي حديث"],
            "excerpt": "يا فؤادي لا تسل أين الهوى\\nكان صرحا من خيال فهوى",
            "rights": "Public domain",
            "rights_url": "https://ar.wikisource.org/wiki/Wikisource:Public_domain"
          },
          "maqam_info": {
            "id": "rast",
            "name": "Maqām Rāst",
            "name_ar": "مقام راست",
            "source": "diarmaqar",
            "url": "https://diarmaqar.net/maqam/rast",
            "tuning_system": {
              "id": "cairocongresstuningcommittee_1932a",
              "name": "Cairo Congress 1932",
              "name_ar": "مؤتمر القاهرة ١٩٣٢"
            },
            "starting_note": "C4",
            "ascending_ajnas": [
              {"id": "jins_rast", "name": "Rāst", "name_ar": "راست", "degree": "1"}
            ],
            "descending_ajnas": [
              {"id": "jins_nahawand", "name": "Nahāwand", "name_ar": "نهاوند", "degree": "5"}
            ],
            "citations": [
              {"source_id": "cairo1932", "page": "42", "url": "https://diarmaqar.net/sources/cairo1932"}
            ],
            "modulation_neighbors": [
              {"id": "suzناک", "name": "Maqām Sūznāk", "name_ar": "مقام سوزناك"}
            ]
          },
          "aliases": [{"alias": "الأطلال", "kind": "primary"}],
          "summary": {"recordings": 5, "in_library": 2, "covers": 1},
          "written_by": [
            {
              "entity": {"id": 10, "mbid": "artist-1", "canonical_name": "Riad Al Sunbati", "type": "artist"},
              "relations": [{"role": "composer", "type": "composer"}]
            }
          ],
          "versions": [
            {
              "recording": {"id": 99, "mbid": "rec-1", "canonical_name": "Al-Atlal (Live)", "type": "recording"},
              "owned": true,
              "attributes": ["live"]
            }
          ]
        }
        """
        let page = try JSONDecoder().decode(WorkPage.self, from: Data(json.utf8))
        #expect(page.work.mbid == "work-mbid-1")
        #expect(page.work.canonicalName == "Maqam Rast: Al-Atlal")
        #expect(page.poem?.source == "ar_wikisource")
        #expect(page.poem?.title == "الأطلال")
        #expect(page.poem?.author == "إبراهيم ناجي")
        #expect(page.poem?.categories == ["قصائد", "شعر عربي حديث"])
        #expect(page.poem?.rights == "Public domain")
        #expect(page.poem?.url?.host == "ar.wikisource.org")
        #expect(page.maqamInfo?.id == "rast")
        #expect(page.maqamInfo?.nameAr == "مقام راست")
        #expect(page.maqamInfo?.tuningSystem?.name == "Cairo Congress 1932")
        #expect(page.maqamInfo?.ascendingAjnas.first?.name == "Rāst")
        #expect(page.maqamInfo?.modulationNeighbors.first?.genreTag == "Sūznāk")
        #expect(page.summary == WorkPage.Summary(recordings: 5, inLibrary: 2, covers: 1))
        #expect(page.writtenBy.count == 1)
        #expect(page.versions.count == 1)
        #expect(page.versions.first?.owned == true)
    }

    @Test func decodesMinimalWorkPageWithoutPoemOrMaqam() throws {
        let json = """
        {
          "work": {
            "mbid": "work-mbid-2",
            "canonical_name": "Untitled Study"
          }
        }
        """
        let page = try JSONDecoder().decode(WorkPage.self, from: Data(json.utf8))
        #expect(page.work.mbid == "work-mbid-2")
        #expect(page.poem == nil)
        #expect(page.maqamInfo == nil)
        #expect(page.summary == WorkPage.Summary(recordings: 0, inLibrary: 0, covers: 0))
        #expect(page.writtenBy.isEmpty)
        #expect(page.versions.isEmpty)
    }
}
