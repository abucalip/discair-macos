import DiscairCore
import DiscairLibrarian
import SwiftUI

/// Modal sheet displaying a musical work's knowledge page, including attributed Arabic Wikisource
/// poetry (`poem`) and DiArMaqAr modal theory (`maqam_info`) when available.
struct WorkDetailSheet: View {
    let work: MusicWork
    let fetchWork: (String) async throws -> WorkPage
    let onOpenGenre: ((LibraryGenre) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var page: WorkPage?
    @State private var errorMessage: String?
    @State private var isLoading = true
    @State private var reloadToken = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if isLoading {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text("Loading work details…")
                                .font(CU.Font.callout.weighted(.regular))
                                .foregroundStyle(CU.textSecondary)
                        }
                        .padding(.vertical, 12)
                    } else if let errorMessage {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(errorMessage)
                                .font(CU.Font.callout.weighted(.regular))
                                .foregroundStyle(CU.textSecondary)
                            Button("Try again") { reloadToken += 1 }
                                .buttonStyle(.bordered)
                        }
                        .padding(.vertical, 8)
                    } else if let page {
                        workBody(page)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 520, idealWidth: 580, minHeight: 360, idealHeight: 520)
        .task(id: "\(work.mbid)-\(reloadToken)") {
            isLoading = true
            errorMessage = nil
            do {
                page = try await fetchWork(work.mbid)
            } catch {
                errorMessage = (error as? DiscairError)?.summary ?? "Could not load work details."
            }
            isLoading = false
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(page?.work.canonicalName.isEmpty == false ? page!.work.canonicalName : (work.title ?? work.mbid))
                    .font(.title3.weight(.semibold))
                    .textSelection(.enabled)
                if let credits = AlbumEditionFormatter.workCreditSummary(work) {
                    Text(credits)
                        .font(CU.Font.callout.weighted(.regular))
                        .foregroundStyle(CU.textSecondary)
                }
            }
            Spacer()
            if let url = work.sourceURL {
                Link("MusicBrainz", destination: url)
                    .font(CU.Font.callout.weighted(.regular))
            }
            Button("Done") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    @ViewBuilder private func workBody(_ page: WorkPage) -> some View {
        if page.summary.recordings > 0 {
            Text(summaryLine(page.summary))
                .font(CU.Font.callout.weighted(.regular))
                .foregroundStyle(CU.textSecondary)
        }

        if let maqam = page.maqamInfo {
            MaqamKnowledgeCard(maqam: maqam) { neighbor in
                dismiss()
                onOpenGenre?(LibraryGenre(name: neighbor.name, tag: neighbor.genreTag))
            }
        }

        if let poem = page.poem, !poem.excerpt.isEmpty || !poem.title.isEmpty {
            WorkPoemCard(poem: poem)
        }

        if !page.writtenBy.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Written by")
                    .font(CU.Font.callout.weighted(.semibold))
                    .foregroundStyle(CU.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(page.writtenBy) { contributor in
                    let roles = contributor.relations.compactMap { $0.role?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(contributor.entity.canonicalName)
                            .font(CU.Font.body.weighted(.medium))
                        if !roles.isEmpty {
                            Text(roles.joined(separator: ", "))
                                .font(CU.Font.callout.weighted(.regular))
                                .foregroundStyle(CU.textSecondary)
                        }
                    }
                }
            }
        }

        if !page.versions.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Recorded versions")
                    .font(CU.Font.callout.weighted(.semibold))
                    .foregroundStyle(CU.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(page.versions.prefix(12)) { version in
                    HStack(spacing: 8) {
                        Text(version.recording.canonicalName)
                            .font(CU.Font.body.weighted(.regular))
                        if version.owned {
                            Text("In library")
                                .font(.system(size: 11, weight: .semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.green.opacity(0.14), in: Capsule())
                                .foregroundStyle(Color.green)
                        }
                        if !version.attributes.isEmpty {
                            Text(version.attributes.joined(separator: " · "))
                                .font(CU.Font.callout.weighted(.regular))
                                .foregroundStyle(CU.textSecondary)
                        }
                    }
                }
            }
        }
    }

    private func summaryLine(_ summary: WorkPage.Summary) -> String {
        var parts = ["\(summary.recordings) \(summary.recordings == 1 ? "recording" : "recordings")"]
        if summary.inLibrary > 0 {
            parts.append("\(summary.inLibrary) in your library")
        }
        if summary.covers > 0 {
            parts.append("\(summary.covers) \(summary.covers == 1 ? "cover" : "covers")")
        }
        return parts.joined(separator: " · ")
    }
}

/// Attributed classical poem card surfaced from Arabic Wikisource (`poem` on `/api/knowledge/work`).
struct WorkPoemCard: View {
    let poem: WorkPage.Poem

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(poem.title.isEmpty ? "Classical poem" : poem.title)
                    .font(CU.Font.callout.weighted(.semibold))
                    .foregroundStyle(.primary)
                if let author = poem.author, !author.isEmpty {
                    Text("· \(author)")
                        .font(CU.Font.callout.weighted(.regular))
                        .foregroundStyle(CU.textSecondary)
                }
                Spacer()
                if let url = poem.url {
                    Link("Arabic Wikisource", destination: url)
                        .font(CU.Font.callout.weighted(.regular))
                }
            }

            if !poem.excerpt.isEmpty {
                Text(poem.excerpt)
                    .font(CU.Font.body.weighted(.regular))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 10) {
                if let rights = poem.rights, !rights.isEmpty {
                    if let rightsURL = poem.rightsURL {
                        Link(rights, destination: rightsURL)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(CU.textSecondary)
                    } else {
                        Text(rights)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(CU.textSecondary)
                    }
                }
                if !poem.categories.isEmpty {
                    Text(poem.categories.prefix(3).joined(separator: " · "))
                        .font(.system(size: 11))
                        .foregroundStyle(CU.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Poem card for \(poem.title)")
    }
}
