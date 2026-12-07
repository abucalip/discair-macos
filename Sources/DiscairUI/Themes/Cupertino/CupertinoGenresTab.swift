import DiscairLibrarian
import SwiftUI

struct CupertinoLibraryGenres: View {
    let state: AppState
    let query: String
    @State private var genres: [LibraryGenre]?
    @State private var profiles: TasteProfiles?
    @State private var error: String?
    @State private var retry = 0
    @State private var shuffleTag: String?
    @State private var shuffleError: String?

    var body: some View {
        Group {
            if let genres, state.libraryBrowse.client != nil {
                CupertinoGenresTab(genres: genres, profiles: profiles, query: query,
                                   open: { state.open(genre: $0) }, shuffle: { shuffleTag = $0.tag })
            } else {
                VStack(alignment: .leading, spacing: CU.Space.s) {
                    if state.libraryBrowse.client == nil {
                        Text("Connect to Librarian in Settings to browse genres.")
                    } else if let error {
                        CUErrorLine(message: error)
                        Button("Try again") { retry += 1 }
                    } else {
                        ProgressView().controlSize(.small).accessibilityLabel("Loading genres")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, CU.Space.xl)
            }
        }
        .task(id: [state.libraryBrowse.connection, retry]) {
            genres = nil
            profiles = nil
            error = nil
            shuffleTag = nil
            guard let client = state.libraryBrowse.client else { return }
            async let taste = try? client.taste()
            do {
                let items = try await client.libraryGenres()
                guard !Task.isCancelled else { return }
                genres = items
                let answer = await taste
                guard !Task.isCancelled else { return }
                profiles = answer?.profiles
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
            }
        }
        .task(id: shuffleTag) {
            guard let tag = shuffleTag, let client = state.libraryBrowse.client else { return }
            let connection = state.libraryBrowse.connection
            defer { if !Task.isCancelled { shuffleTag = nil } }
            do {
                let page = try await client.genre(tag: tag)
                guard !Task.isCancelled, connection == state.libraryBrowse.connection else { return }
                let albums = page.sections.albums.items.filter { $0.owned && $0.id != nil }
                guard !albums.isEmpty else {
                    shuffleError = "This genre has no playable albums."
                    return
                }
                state.playAlbums(albums.map(\.genreAlbumItem), shuffle: true)
            } catch {
                guard !Task.isCancelled, connection == state.libraryBrowse.connection else { return }
                shuffleError = "Could not load this genre’s albums."
            }
        }
        .alert("Could not shuffle genre", isPresented: Binding(
            get: { shuffleError != nil }, set: { if !$0 { shuffleError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(shuffleError ?? "")
        }
    }
}

struct CupertinoGenresTab: View {
    let genres: [LibraryGenre]
    let profiles: TasteProfiles?
    let query: String
    let open: (LibraryGenre) -> Void
    let shuffle: (LibraryGenre) -> Void

    @State private var period = "recent"
    @State private var sort: Sort = .alphabetical
    @State private var otherExpanded = false
    @State private var jumpedLetter: String?

    private enum Sort: String, CaseIterable {
        case alphabetical = "A–Z"
        case albums = "Most albums"
        case played = "Most played"
    }

    var body: some View {
        let window = profiles?.window(period)
        let hasTaste = TasteProfiles.windowNames.contains { profiles?.window($0)?.entries("genre").isEmpty == false }
        let effectiveSort: Sort = !hasTaste && sort == .played ? .alphabetical : sort
        let plays = effectiveSort == .played
            ? Dictionary(uniqueKeysWithValues: GenreListRules.matchedGenres(genres, window: window).compactMap { item in
                item.plays.map { (item.genre.tag, $0) }
            })
            : [:]
        let shown = genres.filter { LibrarySearch.matches([$0.name], query: query) }
        let sorted = shown.sorted { lhs, rhs in
            switch effectiveSort {
            case .albums where lhs.albumCount != rhs.albumCount: return lhs.albumCount > rhs.albumCount
            case .played where plays[lhs.tag, default: 0] != plays[rhs.tag, default: 0]:
                return plays[lhs.tag, default: 0] > plays[rhs.tag, default: 0]
            default:
                let order = lhs.name.localizedStandardCompare(rhs.name)
                return order == .orderedSame ? lhs.tag < rhs.tag : order == .orderedAscending
            }
        }
        let regular = sorted.filter { !GenreListRules.isJunk($0.name) }
        let other = sorted.filter { GenreListRules.isJunk($0.name) }
        let maxAlbums = max(1, genres.map(\.albumCount).max() ?? 0)
        let initials = effectiveSort == .alphabetical ? jumpTargets(regular) : [:]

        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if query.isEmpty, !genres.isEmpty {
                        hero(GenreListRules.topGenres(genres, window: window), hasTaste: hasTaste)
                            .padding(.bottom, CU.Space.l)
                    }
                    listHeader(count: shown.count, hasTaste: hasTaste)
                        .padding(.bottom, CU.Space.s)
                    if !initials.isEmpty {
                        jumpStrip(initials, proxy: proxy)
                            .padding(.bottom, CU.Space.s)
                    }
                    if shown.isEmpty {
                        Text("No genres match.").foregroundStyle(CU.textSecondary)
                            .font(CU.Font.body.font)
                    }
                    ForEach(regular, id: \.tag) { genre in
                        GenreListRow(genre: genre, maxAlbums: maxAlbums, open: open).id(genre.tag)
                    }
                    if !other.isEmpty {
                        DisclosureGroup("Other tags (\(other.count.formatted()))", isExpanded: $otherExpanded) {
                            ForEach(other, id: \.tag) { genre in
                                GenreListRow(genre: genre, maxAlbums: maxAlbums, open: open)
                            }
                        }
                        .font(CU.Font.body.weighted(.medium))
                        .padding(.top, CU.Space.s)
                    }
                }
                .padding(.horizontal, CU.Space.xl)
                .pageBottomClearance()
            }
        }
        .onChange(of: query, initial: true) { _, value in
            jumpedLetter = nil
            otherExpanded = !value.isEmpty
        }
    }

    private func listHeader(count: Int, hasTaste: Bool) -> some View {
        HStack(spacing: CU.Space.s) {
            heading("All genres")
            Text(count.formatted()).font(CU.Font.body.font).foregroundStyle(CU.textSecondary)
            Spacer()
            CUSegmented(Sort.allCases.filter { hasTaste || $0 != .played }.map { ($0, $0.rawValue) },
                        selection: $sort, accessibilityName: "Sort genres")
        }
    }

    private func hero(_ ranking: GenreListRules.Ranking, hasTaste: Bool) -> some View {
        VStack(alignment: .leading, spacing: CU.Space.s) {
            HStack {
                heading(ranking.usesTaste ? "Your top genres" : "Biggest genres")
                Spacer()
                if hasTaste {
                    CUSegmented([("recent", "Recent"), ("mid", "Mid"), ("all_time", "All time")],
                                selection: $period, accessibilityName: "Listening period")
                }
            }
            if ranking.lowSample {
                Text("Few listens in this period").font(CU.Font.caption.font).foregroundStyle(CU.textSecondary)
            }
            GeometryReader { geometry in
                let gap = CU.Space.m
                let width = max(0, (geometry.size.width - 2 * gap) / 4)
                HStack(alignment: .top, spacing: gap) {
                    tile(ranking.genres, index: 0, width: ranking.genres.count == 1 ? geometry.size.width : width * 2)
                    if ranking.genres.count > 1 {
                        VStack(alignment: .leading, spacing: gap) {
                            HStack(spacing: gap) {
                                tile(ranking.genres, index: 1, width: width)
                                tile(ranking.genres, index: 2, width: width)
                            }
                            HStack(spacing: gap) {
                                tile(ranking.genres, index: 3, width: width)
                                tile(ranking.genres, index: 4, width: width)
                            }
                        }
                    }
                }
            }
            .frame(height: 336 + CU.Space.m)
        }
    }

    @ViewBuilder
    private func tile(_ genres: [GenreListRules.RankedGenre], index: Int, width: CGFloat) -> some View {
        if genres.indices.contains(index) {
            GenreHeroTile(item: genres[index], rank: index + 1, open: open, shuffle: shuffle)
                .id(genres[index].genre.tag)
                .frame(width: width, height: index == 0 ? 336 + CU.Space.m : 168)
        }
    }

    private func heading(_ label: String) -> some View {
        Text(label).font(CU.Font.title2.font).tracking(CU.Font.title2.tracking)
            .accessibilityAddTraits(.isHeader)
    }

    private func jumpTargets(_ genres: [LibraryGenre]) -> [String: String] {
        var targets: [String: String] = [:]
        for genre in genres {
            let name = genre.name.trimmingCharacters(in: .whitespacesAndNewlines)
                .folding(options: .diacriticInsensitive, locale: .current)
            guard let initial = name.first, initial.isLetter else { continue }
            let letter = initial.uppercased()
            if targets[letter] == nil { targets[letter] = genre.tag }
        }
        return targets
    }

    private func jumpStrip(_ targets: [String: String], proxy: ScrollViewProxy) -> some View {
        let alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init)
        let letters = alphabet + targets.keys.filter { !alphabet.contains($0) }.sorted()
        let current = jumpedLetter.flatMap { targets[$0] == nil ? nil : $0 } ?? letters.first { targets[$0] != nil }
        return ScrollView(.horizontal) {
            HStack(spacing: CU.Space.s) {
                ForEach(letters, id: \.self) { letter in
                    Button(letter) {
                        guard let tag = targets[letter] else { return }
                        jumpedLetter = letter
                        proxy.scrollTo(tag, anchor: .top)
                    }
                    .buttonStyle(.plain)
                    .disabled(targets[letter] == nil)
                    .foregroundStyle(current == letter ? CU.accent : CU.textSecondary)
                    .opacity(targets[letter] == nil ? 0.45 : 1)
                    .accessibilityLabel("Jump to \(letter)")
                    .accessibilityAddTraits(current == letter ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
        .font(CU.Font.caption.weighted(.semibold))
    }
}
