import SwiftUI

/// The album spread under the track table: liner notes, credits, MusicBrainz data, similar artists, reviews.
/// A part with nothing to show is left out. No mockup exists; it reuses the Album screen's own parts.
struct CupertinoAlbumSpread: View {
    enum Part { case notes, credits, reviews }
    let state: AppState
    let part: Part
    @State private var cbIndex = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let spread = state.spread
        VStack(alignment: .leading, spacing: 0) {
            switch part {
            case .reviews: reviews
            case .notes, .credits:
                if spread.loading && !state.albumCredits.hasDetails && state.albumCredits.groups.isEmpty {
                    Text("Loading…").foregroundStyle(CU.textSecondary)
                } else if part == .notes {
                    let c = spread.content ?? AlbumSpreadContent()
                    if !c.isEmpty || state.related.editionIdentity != nil || state.albumCredits.hasDetails {
                        notes(c)
                    } else {
                        Text("Navidrome has no notes, credits or links for this album.").foregroundStyle(CU.textSecondary)
                    }
                } else {
                    credits(spread.content ?? AlbumSpreadContent())
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The notes column's width, the same as the artist page's.
    private var column: CGFloat { ArtistSpacing.columnWidth }

    /// Liner notes first, then the album's facts and the links at the bottom.
    @ViewBuilder private func notes(_ c: AlbumSpreadContent) -> some View {
        notesColumn(c).frame(maxWidth: column, alignment: .leading)
    }

    @ViewBuilder private func notesColumn(_ c: AlbumSpreadContent) -> some View {
        if let notes = c.notes {
            // The same reading width as the artist's biography, aligned to the leading edge like the other tabs.
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(BioParagraphs.split(notes).enumerated()), id: \.offset) { _, p in JustifiedText(text: p, size: 14) }
                if let src = c.notesSource, !src.isEmpty {
                    if let u = c.notesURL { Link(src, destination: u).font(CU.Font.callout.weighted(.regular)) }
                    else { Text(src).font(CU.Font.callout.weighted(.regular)).foregroundStyle(CU.textSecondary) }
                }
            }
        } else if c.facts.isEmpty && c.musicBrainzURL == nil && c.lastFmURL == nil {
            Text("No liner notes for this album.").foregroundStyle(CU.textSecondary)
        }
        if !c.facts.isEmpty || c.musicBrainzURL != nil || c.lastFmURL != nil {
            Color.clear.frame(height: 24)
            section("MusicBrainz and links") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(c.facts) { f in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(f.label).foregroundStyle(CU.textSecondary).frame(width: 150, alignment: .leading)
                            Text(f.value).textSelection(.enabled)
                        }
                        .font(CU.Font.body.weighted(.regular)).accessibilityElement(children: .combine)
                    }
                    HStack(spacing: 16) {
                        if let u = c.musicBrainzURL { Link("Open on MusicBrainz", destination: u) }
                        if let u = c.lastFmURL { Link("Open on Last.fm", destination: u) }
                    }
                    .font(CU.Font.body.weighted(.regular)).padding(.top, 4)
                }
            }
        }
        if let edition = state.related.editionIdentity {
            AlbumEditionSection(
                edition: edition,
                fetchWork: state.libraryBrowse.client.map { client in
                    { mbid in try await client.work(mbid: mbid) }
                },
                onOpenGenre: { genre in state.open(genre: genre) }
            )
        }
        if state.albumCredits.hasDetails {
            dossierDetails(state.albumCredits)
        }
    }

    @ViewBuilder private func dossierDetails(_ dossier: AlbumCreditsModel) -> some View {
        if !dossier.recordingPlaces.isEmpty {
            section("Recording places") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(dossier.recordingPlaces) { p in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(p.relation).foregroundStyle(CU.textSecondary).frame(width: 150, alignment: .leading)
                            Text(Self.placeLine(p)).textSelection(.enabled)
                        }
                        .font(CU.Font.body.weighted(.regular)).accessibilityElement(children: .combine)
                    }
                }
            }
        }
        if !dossier.labels.isEmpty {
            section("Labels and catalogue") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(dossier.labels) { l in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(l.name).foregroundStyle(CU.textSecondary).frame(width: 150, alignment: .leading)
                            Text(l.catalogueNumbers.isEmpty ? "—" : l.catalogueNumbers.joined(separator: ", ")).textSelection(.enabled)
                        }
                        .font(CU.Font.body.weighted(.regular)).accessibilityElement(children: .combine)
                    }
                }
            }
        }
        if !dossier.editions.isEmpty {
            section("Release family") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(dossier.editions.prefix(10)) { e in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            HStack(spacing: 6) {
                                Text(e.title).lineLimit(1)
                                if e.owned {
                                    Text("Owned")
                                        .font(CU.Font.caption.weighted(.semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(CU.textSecondary.opacity(0.14), in: Capsule())
                                }
                            }
                            .foregroundStyle(CU.textSecondary)
                            .frame(width: 150, alignment: .leading)
                            Text(e.summary.isEmpty ? "—" : e.summary).textSelection(.enabled)
                        }
                        .font(CU.Font.body.weighted(.regular)).accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    static func placeLine(_ p: AlbumRecordingPlace) -> String {
        var parts = [p.name]
        if let d = p.dates, !d.isEmpty { parts.append("(\(d))") }
        if !p.tracks.isEmpty {
            let trackText = p.tracks.count <= 3 ? p.tracks.joined(separator: ", ") : "\(p.tracks.count) tracks"
            parts.append("— \(trackText)")
        }
        return parts.joined(separator: " ")
    }

    static func personDisplay(_ p: ExtendedCreditPerson) -> String {
        var details: [String] = []
        if !p.tracks.isEmpty {
            details.append(p.tracks.count <= 2 ? p.tracks.joined(separator: ", ") : "\(p.tracks.count) tracks")
        }
        if let d = p.dates, !d.isEmpty { details.append(d) }
        return details.isEmpty ? p.name : "\(p.name) (\(details.joined(separator: " · ")))"
    }

    /// The extended credits from the knowledge base, then the credits Navidrome holds for the album.
    @ViewBuilder private func credits(_ c: AlbumSpreadContent) -> some View {
        let extended = state.albumCredits
        if !extended.groups.isEmpty {
            creditList(extended.groups.map { ($0.role, $0.people.map(Self.personDisplay)) })
            if extended.truncated { Text("The list is cut short; the knowledge base holds more.").font(CU.Font.callout.weighted(.regular)).foregroundStyle(CU.textSecondary).padding(.top, 8) }
        } else if !c.credits.isEmpty {
            creditList(c.credits.map { ($0.title, $0.names) })
        } else if extended.loading {
            Text("Loading credits…").foregroundStyle(CU.textSecondary)
        } else if extended.coverage == "pending" {
            Text("Knowledge base credits are not loaded yet.").foregroundStyle(CU.textSecondary)
        } else if extended.coverage == "no_relationships_in_slice" {
            Text("No credits in the current knowledge slice for this album.").foregroundStyle(CU.textSecondary)
        } else {
            Text("No credits for this album.").foregroundStyle(CU.textSecondary)
        }
    }

    /// A long list of names breaks after every fourth full name.
    static func creditLines(_ names: [String], perLine: Int = 4) -> String {
        stride(from: 0, to: names.count, by: perLine).map { names[$0..<min($0 + perLine, names.count)].joined(separator: ", ") }.joined(separator: ",\n")
    }

    private func creditList(_ rows: [(String, [String])]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, g in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(g.0).foregroundStyle(CU.textSecondary).frame(width: 150, alignment: .leading)
                    Text(Self.creditLines(g.1)).textSelection(.enabled)
                }
                .font(CU.Font.body.weighted(.regular)).accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private var reviews: some View {
        switch state.spread.reviews {
        case .idle: Text("Reviews need a Librarian sign-in.").foregroundStyle(CU.textSecondary)
        case .loading: Text("Loading reviews…").foregroundStyle(CU.textSecondary)
        case .failed:
            HStack { Text("Reviews could not be loaded.").foregroundStyle(CU.textSecondary); retryButton }
        case .loaded(let list, let retryable):
            let cbList = state.spread.critiquebrainz
            VStack(alignment: .leading, spacing: 12) {
                if !cbList.isEmpty {
                    critiqueBrainzBlock(cbList)
                        .onChange(of: cbList) { cbIndex = 0 }
                    if !list.isEmpty {
                        Divider()
                    }
                }
                if list.isEmpty && cbList.isEmpty {
                    Text(retryable ? "No reviews found. Some sources did not answer." : "No reviews found for this album.")
                        .foregroundStyle(CU.textSecondary)
                }
                ForEach(list) { r in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\u{201C}\(r.quote)\u{201D}").font(CU.Font.body.weighted(.regular)).lineSpacing(3).textSelection(.enabled)
                        Link("Read the full review at \(r.source)", destination: r.url).font(CU.Font.callout.weighted(.regular))
                    }
                    .accessibilityElement(children: .combine)
                }
                if retryable && !list.isEmpty { Text("Some sources did not answer.").font(CU.Font.callout.weighted(.regular)).foregroundStyle(CU.textSecondary) }
                if retryable { retryButton }
            }
        }
    }

    @ViewBuilder private func critiqueBrainzBlock(_ cbList: [SpreadCritiqueBrainzReview]) -> some View {
        let safeIndex = cbIndex % cbList.count
        let cb = cbList[safeIndex]
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(cb.language)
                    .font(CU.Font.caption.weighted(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(CU.textSecondary.opacity(0.14), in: Capsule())
                if let origin = cb.origin {
                    Text(origin)
                        .font(CU.Font.callout.weighted(.medium))
                        .foregroundStyle(CU.textSecondary)
                }
                Spacer()
                if cbList.count > 1 {
                    Text("\(safeIndex + 1) / \(cbList.count)")
                        .font(CU.Font.caption.weighted(.medium))
                        .foregroundStyle(CU.textSecondary)
                        .monospacedDigit()
                    Button {
                        if reduceMotion {
                            cbIndex = (safeIndex + 1) % cbList.count
                        } else {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                cbIndex = (safeIndex + 1) % cbList.count
                            }
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(CU.Font.callout.weighted(.semibold))
                    }
                    .buttonStyle(CapsuleButtonStyle(small: true))
                    .accessibilityLabel("Next review, \(safeIndex + 1) of \(cbList.count)")
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(cb.paragraphs.enumerated()), id: \.offset) { _, p in
                    Text(p)
                        .font(CU.Font.body.weighted(.regular))
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .environment(\.layoutDirection, cb.language == "AR" ? .rightToLeft : .leftToRight)

            HStack(spacing: 6) {
                Text(cb.author)
                    .font(CU.Font.callout.weighted(.medium))
                    .foregroundStyle(CU.textSecondary)
                if let rating = cb.rating {
                    Text("· \(rating)/5")
                        .font(CU.Font.callout.weighted(.regular))
                        .foregroundStyle(CU.textSecondary)
                }
                Text("·")
                    .font(CU.Font.callout.weighted(.regular))
                    .foregroundStyle(CU.textSecondary)
                if let licenseUrl = cb.licenseUrl {
                    Link(cb.license, destination: licenseUrl)
                        .font(CU.Font.callout.weighted(.regular))
                } else {
                    Text(cb.license)
                        .font(CU.Font.callout.weighted(.regular))
                        .foregroundStyle(CU.textSecondary)
                }
                Text("·")
                    .font(CU.Font.callout.weighted(.regular))
                    .foregroundStyle(CU.textSecondary)
                Link("CritiqueBrainz", destination: cb.url)
                    .font(CU.Font.callout.weighted(.regular))
            }
        }
    }

    private var retryButton: some View {
        Button("Try again") { Task { await state.retrySpreadReviews() } }.buttonStyle(CapsuleButtonStyle(small: true))
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ body: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(CU.Font.callout.weighted(.semibold)).foregroundStyle(CU.textSecondary)
                .accessibilityAddTraits(.isHeader)
            body()
        }
        .padding(.top, 16).frame(maxWidth: .infinity, alignment: .leading)
    }
}
