import DiscairLibrarian
import SwiftUI

/// Formatting helpers for edition, recording, and musical work verification details.
enum AlbumEditionFormatter {
    static func evidenceLabel(_ raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "tagged_recording": "Tagged"
        case "acoustid": "Fingerprint"
        case "acoustid_isrc": "Fingerprint & ISRC"
        case "isrc": "ISRC"
        default: raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    static func workCreditSummary(_ work: MusicWork) -> String? {
        let parts = work.credits.compactMap { credit -> String? in
            guard let name = credit.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
            let role = credit.role.trimmingCharacters(in: .whitespacesAndNewlines).capitalized
            return role.isEmpty ? name : "\(role): \(name)"
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func trackSubtitle(for songID: String?, in edition: EditionIdentity?) -> String? {
        guard let songID, !songID.isEmpty, let recording = edition?.recordings[songID] else { return nil }
        guard let firstWork = recording.works.first else { return nil }
        return workCreditSummary(firstWork)
    }
}

/// Edition verification details, attributed pressing facts, and linked musical works for the album Details tab.
struct AlbumEditionSection: View {
    let edition: EditionIdentity
    var fetchWork: ((String) async throws -> WorkPage)? = nil
    var onOpenGenre: ((LibraryGenre) -> Void)? = nil

    @State private var selectedWork: MusicWork?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text("Edition & Recordings")
                    .font(CU.Font.callout.weighted(.semibold))
                    .foregroundStyle(CU.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                Text(edition.isConfirmed ? "Verified edition" : "Unconfirmed edition")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(
                        (edition.isConfirmed ? Color.green : Color.orange).opacity(0.16),
                        in: Capsule()
                    )
                    .foregroundStyle(edition.isConfirmed ? Color.green : Color.orange)
            }

            if edition.isConfirmed {
                confirmedFieldsView
            } else if !edition.candidates.isEmpty {
                ambiguousCandidatesView
            }

            if !edition.distinctWorks.isEmpty {
                worksView
            }
        }
        .padding(.top, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .sheet(item: $selectedWork) { work in
            if let fetchWork {
                WorkDetailSheet(work: work, fetchWork: fetchWork, onOpenGenre: onOpenGenre)
            }
        }
    }

    @ViewBuilder private var confirmedFieldsView: some View {
        let f = edition.fields
        VStack(alignment: .leading, spacing: 8) {
            if let orig = f.originalReleaseDate {
                factRow("Original release", value: orig.value, url: orig.sourceURL)
            }
            if let edDate = f.editionDate {
                factRow("Edition date", value: edDate.value, url: edDate.sourceURL)
            }
            if let formats = f.formats, !formats.value.isEmpty {
                factRow("Format", value: formats.value.joined(separator: ", "), url: formats.sourceURL)
            }
            if let labels = f.labelCatalogNumbers {
                let formatted = labels.value.map(\.formatted).filter { !$0.isEmpty }
                if !formatted.isEmpty {
                    factRow("Label & Cat#", value: formatted.joined(separator: "; "), url: labels.sourceURL)
                }
            }
            if let barcode = f.barcode {
                factRow("Barcode", value: barcode.value, url: barcode.sourceURL)
            }
            if let mbid = edition.releaseMBID, let url = URL(string: "https://musicbrainz.org/release/\(mbid)") {
                Link("View pressing on MusicBrainz", destination: url)
                    .font(CU.Font.callout.weighted(.regular))
                    .padding(.top, 2)
            }
        }
    }

    @ViewBuilder private var ambiguousCandidatesView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Multiple pressings match this album. No single edition is confirmed yet.")
                .font(CU.Font.callout.weighted(.regular))
                .foregroundStyle(CU.textSecondary)
            ForEach(edition.candidates.prefix(3)) { candidate in
                HStack(spacing: 8) {
                    if let url = candidate.sourceURL {
                        Link(candidate.releaseMBID, destination: url)
                            .font(.system(size: 12, design: .monospaced))
                    } else {
                        Text(candidate.releaseMBID)
                            .font(.system(size: 12, design: .monospaced))
                    }
                    Text("score \(candidate.score)")
                        .font(CU.Font.callout.weighted(.regular))
                        .foregroundStyle(CU.textSecondary)
                }
            }
        }
    }

    @ViewBuilder private var worksView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Musical works")
                .font(CU.Font.callout.weighted(.semibold))
                .foregroundStyle(CU.textSecondary)
                .padding(.top, 4)
                .accessibilityAddTraits(.isHeader)
            ForEach(edition.distinctWorks) { work in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        if fetchWork != nil, !work.mbid.isEmpty {
                            Button(work.title ?? work.mbid) {
                                selectedWork = work
                            }
                            .buttonStyle(.link)
                            .font(CU.Font.body.weighted(.semibold))
                        } else if let url = work.sourceURL {
                            Link(work.title ?? work.mbid, destination: url)
                                .font(CU.Font.body.weighted(.semibold))
                        } else {
                            Text(work.title ?? work.mbid)
                                .font(CU.Font.body.weighted(.semibold))
                        }
                        if let iswc = work.iswcs.first {
                            Text(iswc)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(CU.textSecondary)
                        }
                    }
                    if let credits = AlbumEditionFormatter.workCreditSummary(work) {
                        Text(credits)
                            .font(CU.Font.callout.weighted(.regular))
                            .foregroundStyle(CU.textSecondary)
                    }
                }
            }
        }
    }

    private func factRow(_ label: String, value: String, url: URL?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .foregroundStyle(CU.textSecondary)
                .frame(width: 150, alignment: .leading)
            if let url {
                Link(value, destination: url)
            } else {
                Text(value).textSelection(.enabled)
            }
        }
        .font(CU.Font.body.weighted(.regular))
        .accessibilityElement(children: .combine)
    }
}
