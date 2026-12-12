import CoreImage
import DiscairCore
import DiscairLibrarian
import SwiftUI

struct CupertinoLibraryArtists: View {
    let state: AppState
    let query: String
    @State private var directory: [LibraryArtist]?
    @State private var profiles: TasteProfiles?
    @State private var insights: ArtistInsightsResponse?
    @State private var error: String?
    @State private var retry = 0
    @State private var filterRetry = 0
    @State private var filterResult: (request: LibraryBrowseRequest, artists: [LibraryArtist]?, error: String?)?
    @State private var pending: Action?
    @State private var actionError: String?

    private struct Action: Equatable {
        let artist: ArtistItem
        let radio: Bool
    }

    private enum DirectoryError: String, Error {
        case building = "The library index is building."
        case unavailable = "The library index is unavailable."
        case changed = "The library changed while loading artists."
        case duplicatePage = "The library returned a duplicate artist page."
    }

    var body: some View {
        let client = state.libraryBrowse.client
        let local = client == nil ? state.library.artists : []
        let phase = state.library.phase
        let filterRequest = LibraryBrowseRequest(connection: state.libraryBrowse.connection, query: query,
                                                 filter: String(filterRetry))
        let filter = filterResult.flatMap { $0.request == filterRequest ? $0 : nil }
        Group {
            if let directory, client != nil {
                VStack(alignment: .leading, spacing: CU.Space.s) {
                    if let message = filter?.error {
                        HStack(spacing: CU.Space.s) {
                            CUErrorLine(message: message)
                            Button("Try again") { filterRetry += 1 }
                        }
                        .padding(.horizontal, CU.Space.xl)
                    }
                    tab(directory, localByID: [:], serverMatches: filter?.artists)
                }
            } else if client == nil, phase == .loaded || phase == .sample {
                tab(local.map {
                    LibraryArtist(id: String($0.id), key: $0.artistKey ?? LibrarianClient.artistRouteKey($0.name),
                                  name: $0.name, albumCount: $0.albumCount)
                }, localByID: Dictionary(uniqueKeysWithValues: local.map { (String($0.id), $0) }))
            } else {
                VStack(alignment: .leading, spacing: CU.Space.s) {
                    if let message = client == nil ? localError : error {
                        CUErrorLine(message: message)
                        Button("Try again") { retry += 1 }
                    } else {
                        ProgressView().controlSize(.small).accessibilityLabel("Loading artists")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, CU.Space.xl)
            }
        }
        .task(id: [state.libraryBrowse.connection, retry]) {
            let browse = state.libraryBrowse
            let connection = browse.connection
            directory = retry == 0 ? browse.cachedArtists() : nil
            profiles = nil
            insights = nil
            error = nil
            pending = nil
            guard let client else {
                if retry > 0, let navidrome = state.session?.navidrome {
                    await state.library.load(navidrome: navidrome, librarian: nil)
                }
                return
            }
            async let taste = try? client.taste()
            async let recent = try? client.recentArtistInsights()
            do {
                if directory == nil {
                    let rows = try await loadDirectory(client)
                    guard !Task.isCancelled, connection == browse.connection else { return }
                    browse.cacheArtists(rows, connection: connection)
                    directory = rows
                }
                let response = await taste
                guard !Task.isCancelled else { return }
                profiles = response?.profiles
                let shelves = await recent
                guard !Task.isCancelled else { return }
                insights = shelves
            } catch {
                guard !Task.isCancelled else { return }
                self.error = (error as? DirectoryError)?.rawValue ?? ErrorMapping.map(error).summary
            }
        }
        .task(id: filterRequest) {
            filterResult = nil
            guard let client, !query.isEmpty else { return }
            do {
                try await Task.sleep(for: .milliseconds(180))
                let matches = try await loadDirectory(client, query: query)
                guard !Task.isCancelled else { return }
                filterResult = (filterRequest, matches, nil)
            } catch {
                guard !Task.isCancelled else { return }
                filterResult = (filterRequest, nil, (error as? DirectoryError)?.rawValue ?? ErrorMapping.map(error).summary)
            }
        }
        .task(id: pending) {
            guard let pending else { return }
            defer { if !Task.isCancelled { self.pending = nil } }
            await perform(pending, client: client)
        }
        .alert("Artist playback", isPresented: Binding(get: { actionError != nil }, set: {
            if !$0 { actionError = nil }
        })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(actionError ?? "")
        }
    }

    private var localError: String? {
        if case .failed(let message) = state.library.phase { return message }
        return nil
    }

    private func tab(_ artists: [LibraryArtist], localByID: [String: ArtistItem],
                     serverMatches: [LibraryArtist]? = nil) -> some View {
        let byID = Dictionary(uniqueKeysWithValues: (serverMatches ?? artists).enumerated().map { index, artist in
            (artist.id, localByID[artist.id] ?? LibraryBrowse.artist(artist, index: index))
        })
        return CupertinoArtistsTab(artists: artists, profiles: profiles, insights: insights, query: query,
                                   serverMatches: serverMatches,
                                   hasLibraryIndex: state.libraryBrowse.client != nil,
                                   radioAvailable: state.radioMix.isConnected, actionPending: pending != nil,
                                   open: { id in
            if let artist = byID[id] { state.open(artist: artist, owned: true) }
        }, play: { id in
            if let artist = byID[id] { pending = Action(artist: artist, radio: false) }
        }, radio: { id in
            if let artist = byID[id] { pending = Action(artist: artist, radio: true) }
        })
    }

    private func loadDirectory(_ client: LibrarianClient, query: String? = nil) async throws -> [LibraryArtist] {
        var artists: [LibraryArtist] = []
        var cursors = Set<String>()
        var ids = Set<String>()
        var cursor: String?
        var snapshot: String?
        repeat {
            try Task.checkCancellation()
            let page = try await client.libraryArtists(query: query, cursor: cursor, limit: 200)
            guard page.indexState == .fresh || page.indexState == .stale else {
                throw page.indexState == .building ? DirectoryError.building : DirectoryError.unavailable
            }
            guard cursor == nil || snapshot == page.snapshotAt else {
                throw DirectoryError.changed
            }
            snapshot = page.snapshotAt
            artists += page.items.filter { ids.insert($0.id).inserted }
            cursor = page.nextCursor
            if let cursor, !cursors.insert(cursor).inserted {
                throw DirectoryError.duplicatePage
            }
        } while cursor != nil
        return artists
    }

    private func perform(_ action: Action, client: LibrarianClient?) async {
        let artist = action.artist
        let connection = state.libraryBrowse.connection
        let key = artist.artistKey ?? LibrarianClient.artistRouteKey(artist.name)
        if action.radio {
            guard let client, state.radioMix.isConnected else { return }
            let localID = artist.musicBrainzID
                ?? state.library.artists.first { $0.remoteID != nil && $0.remoteID == artist.remoteID }?.musicBrainzID
            let mbid: String?
            if let localID, UUID(uuidString: localID) != nil {
                mbid = localID
            } else {
                let detail = try? await client.libraryArtistEnrichment(key: key, id: artist.remoteID, name: artist.name)
                mbid = detail?.sections.artist?.artist?.mbid
            }
            guard !Task.isCancelled, connection == state.libraryBrowse.connection else { return }
            guard let mbid, UUID(uuidString: mbid) != nil else {
                actionError = "Artist radio needs a MusicBrainz ID for \(artist.name)."
                return
            }
            state.radioMix.open(.init(kind: .artist, artistMBID: mbid))
            return
        }
        let detail = try? await client?.libraryArtistDetail(key: key, id: artist.remoteID)
        guard !Task.isCancelled, connection == state.libraryBrowse.connection else { return }
        if let section = detail?.sections.ownedAlbums, section.available,
           let album = section.items.min(by: { ($0.year ?? 0) < ($1.year ?? 0) }) {
            state.actions.play(album: LibraryBrowse.artistAlbum(album, artist: artist.name, index: 2000))
            return
        }
        if let id = artist.remoteID, let navidrome = state.session?.navidrome,
           let response = try? await navidrome.artist(id: id),
           let album = response.albums.min(by: { ($0.year ?? 0) < ($1.year ?? 0) }) {
            guard !Task.isCancelled, connection == state.libraryBrowse.connection else { return }
            state.actions.play(album: LibraryModel.item(album, index: 2000))
            return
        }
        guard !Task.isCancelled, connection == state.libraryBrowse.connection else { return }
        actionError = "Could not load a playable album by \(artist.name)."
    }
}

struct CupertinoArtistsTab: View {
    let artists: [LibraryArtist]
    let profiles: TasteProfiles?
    let insights: ArtistInsightsResponse?
    let query: String
    var serverMatches: [LibraryArtist]?
    var hasLibraryIndex = true
    var radioAvailable = true
    var actionPending = false
    var now = Date.now
    let open: (String) -> Void
    let play: (String) -> Void
    let radio: (String) -> Void

    @State private var period: ArtistListRules.Period = .recent
    @State private var sort: Sort = .name
    @State private var jumpedLetter: String?
    @State private var recentExpanded = false
    @State private var spotlightColor: (id: String, hue: Double)?

    private enum Sort: String, CaseIterable {
        case name = "A–Z"
        case albums = "Most albums"
        case played = "Most played"
        case added = "Added"
    }

    private var columns: [GridItem] {
        [.init(.flexible(), spacing: CU.Space.l), .init(.flexible())]
    }

    var body: some View {
        let hasTaste = ArtistListRules.hasTaste(profiles)
        let ranking = ArtistListRules.ranking(artists, window: profiles?.window(period.rawValue))
        let options = Sort.allCases.filter { ($0 != .played || hasTaste) && ($0 != .added || hasLibraryIndex) }
        let effectiveSort = options.contains(sort) ? sort : .name
        let rows = sortedArtists(effectiveSort)
        let groups = effectiveSort == .name ? Dictionary(grouping: rows, by: letter) : [:]
        let letters = groups.keys.filter { $0 != "#" }.sorted() + (groups["#"] == nil ? [] : ["#"])
        let ownedIDs = Set(artists.map(\.id))

        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if query.isEmpty {
                        if let spotlight = ranking.artists.first {
                            hero(spotlight, ranking: ranking, hasTaste: hasTaste)
                                .padding(.bottom, CU.Space.l)
                        }
                        let recent = ArtistListRules.recent(insights).filter { ownedIDs.contains($0.artistID) }
                        if !recent.isEmpty {
                            let allRecent = insights?.recent.filter { ownedIDs.contains($0.artistID) } ?? recent
                            recentSection(recent, all: allRecent).padding(.bottom, CU.Space.l)
                        }
                        let rediscover = ArtistListRules.rediscover(insights, now: now).filter { ownedIDs.contains($0.artistID) }
                        if !rediscover.isEmpty { rediscoverSection(rediscover).padding(.bottom, CU.Space.l) }
                    }
                    VStack(alignment: .leading, spacing: CU.Space.s) {
                        HStack(spacing: CU.Space.s) {
                            heading("All artists")
                            Text(rows.count.formatted()).font(CU.Font.body.font)
                                .foregroundStyle(CU.textSecondary).monospacedDigit()
                            Spacer()
                            CUSegmented(options.map { ($0, $0.rawValue) }, selection: $sort, accessibilityName: "Sort artists")
                        }
                        if !letters.isEmpty { jumpStrip(letters, proxy: proxy) }
                        if rows.isEmpty {
                            Text(query.isEmpty ? "No artists in your library." : "No artists match.")
                                .font(CU.Font.body.font).foregroundStyle(CU.textSecondary)
                        }
                    }
                    .padding(.bottom, CU.Space.s)
                    if effectiveSort == .name {
                        ForEach(letters, id: \.self) { initial in
                            Section {
                                indexGrid(groups[initial] ?? [], played: ranking.playedArtistIDs)
                                    .padding(.bottom, CU.Space.m)
                            } header: {
                                heading(initial).foregroundStyle(CU.accent).padding(.bottom, CU.Space.xs).id(initial)
                            }
                        }
                    } else {
                        indexGrid(rows, played: ranking.playedArtistIDs)
                    }
                }
                .padding(.horizontal, CU.Space.xl)
                .padding(.top, CU.Space.xs)
                .pageBottomClearance()
            }
            .scrollEdgeEffectStyle(.hard, for: .top)
        }
        .background(CU.content)
        .foregroundStyle(CU.text)
        .onChange(of: query) { jumpedLetter = nil }
        .onChange(of: effectiveSort, initial: true) { sort = effectiveSort }
    }

    private func sortedArtists(_ sort: Sort) -> [LibraryArtist] {
        let matches = serverMatches ?? (query.isEmpty ? artists : artists.filter {
            LibrarySearch.matches([$0.name], query: query)
        })
        return matches.sorted { lhs, rhs in
            switch sort {
            case .albums where lhs.albumCount != rhs.albumCount: return lhs.albumCount > rhs.albumCount
            case .played where lhs.playCount != rhs.playCount: return lhs.playCount > rhs.playCount
            case .added where lhs.added != rhs.added: return (lhs.added ?? "") > (rhs.added ?? "")
            default:
                let order = lhs.name.localizedStandardCompare(rhs.name)
                return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
            }
        }
    }

    private func letter(_ artist: LibraryArtist) -> String {
        let item = LibraryBrowse.artist(artist, index: 0)
        return item.letter
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(CU.Font.title2.font).tracking(CU.Font.title2.tracking)
            .accessibilityAddTraits(.isHeader)
    }

    private func hero(_ first: ArtistListRules.RankedArtist, ranking: ArtistListRules.Ranking, hasTaste: Bool) -> some View {
        VStack(alignment: .leading, spacing: CU.Space.s) {
            HStack {
                heading(ranking.title)
                Spacer()
                if hasTaste {
                    CUSegmented(ArtistListRules.Period.allCases.map { ($0, $0.title) },
                                selection: $period, accessibilityName: "Listening period")
                }
            }
            if let caption = ranking.caption {
                Text(caption).font(CU.Font.caption.font).foregroundStyle(CU.textSecondary)
            }
            GeometryReader { geometry in
                let rest = Array(ranking.artists.dropFirst())
                let width = rest.isEmpty ? geometry.size.width : min(420, max(340, geometry.size.width * 0.4))
                HStack(alignment: .top, spacing: CU.Space.l) {
                    spotlight(first).frame(width: width)
                    if let runnerUp = rest.first {
                        VStack(spacing: CU.Space.s) {
                            ForEach(Array(rest.enumerated()), id: \.element.artist.id) { index, item in
                                leaderboardRow(item, rank: index + 2,
                                               maxCount: runnerUp.plays ?? runnerUp.artist.albumCount)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .frame(height: 288)
        }
    }

    private func spotlight(_ item: ArtistListRules.RankedArtist) -> some View {
        let artist = item.artist
        let hue = spotlightColor.flatMap { $0.id == artist.id ? $0.hue : nil }
            ?? LibraryModel.hue(for: artist.name) / 360
        let subtitle = stat(item)
        let shape = RoundedRectangle(cornerRadius: CU.Shell.rowRadius, style: .continuous)
        return ZStack(alignment: .bottomLeading) {
            Button { open(artist.id) } label: {
                VStack(alignment: .leading, spacing: 0) {
                    ArtistsTabPortrait(id: hasLibraryIndex ? artist.id : nil, name: artist.name, size: 112) { image in
                        spotlightColor = image.flatMap(Self.portraitHue).map { (artist.id, $0) }
                    }
                        .overlay(Circle().strokeBorder(CU.onMedia.opacity(0.35), lineWidth: 2))
                        .padding(.bottom, CU.Space.m)
                    Text(item.plays == nil ? "#1 · MOST ALBUMS" : "#1 · ON REPEAT")
                        .font(CU.Font.eyebrow.font).tracking(CU.Font.eyebrow.tracking).opacity(0.85)
                        .padding(.bottom, CU.Space.xs)
                    Text(artist.name).font(CU.Font.title1.font).tracking(CU.Font.title1.tracking).lineLimit(1)
                    Text(subtitle).font(CU.Font.callout.font).monospacedDigit().opacity(0.85).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(CU.Space.l)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .contentShape(shape)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(artist.name), \(item.plays == nil ? "#1 by album count" : "#1 on repeat"), \(subtitle)")

            HStack(spacing: CU.Space.s) {
                Button { play(artist.id) } label: {
                    Label("Play", systemImage: "play.fill")
                        .capsulePill(size: .small, foreground: CU.shadowInk, fill: CU.onMedia)
                }
                .buttonStyle(.plain).disabled(actionPending)
                Button { radio(artist.id) } label: { Label("Artist radio", systemImage: "dot.radiowaves.left.and.right") }
                    .buttonStyle(CapsuleButtonStyle(small: true, outlined: true, translucent: true))
                    .disabled(!radioAvailable || actionPending)
            }
            .padding(CU.Space.l)
        }
        .foregroundStyle(CU.onMedia)
        .background {
            LinearGradient(colors: [CU.artwork(hue: hue, saturation: 0.78, brightness: 0.43),
                                    CU.artwork(hue: hue, saturation: 0.64, brightness: 0.94)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(CU.shadowInk.opacity(0.45))
        }
        .clipShape(shape)
    }

    private static func portraitHue(_ image: NSImage) -> Double? {
        guard let bitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let input = CIImage(cgImage: bitmap)
        let average = input.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: input.extent)])
        var pixel = [UInt8](repeating: 0, count: 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        CIContext().render(average, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: colorSpace)
        let color = NSColor(srgbRed: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
                            blue: CGFloat(pixel[2]) / 255, alpha: 1)
        return color.saturationComponent > 0.12 ? color.hueComponent : nil
    }

    private func stat(_ item: ArtistListRules.RankedArtist) -> String {
        guard let plays = item.plays else { return albums(item.artist.albumCount) }
        let count = playCount(plays)
        guard let share = item.share else { return count }
        let percent = share.formatted(.percent.precision(.fractionLength(0)))
        return "\(count) · \(percent) of your listening"
    }

    private func leaderboardRow(_ item: ArtistListRules.RankedArtist, rank: Int, maxCount: Int) -> some View {
        let artist = item.artist
        let count = item.plays ?? artist.albumCount
        let label = item.plays.map(playCount) ?? albums(count)
        return Button { open(artist.id) } label: {
            HStack(spacing: CU.Space.s) {
                Text(rank.formatted()).font(CU.Font.headline.font).foregroundStyle(CU.accent)
                    .monospacedDigit().frame(width: 18, alignment: .leading)
                portrait(artist.id, name: artist.name, size: 36)
                Text(artist.name).font(CU.Font.headline.font).lineLimit(1)
                    .frame(minWidth: 64, idealWidth: 150, maxWidth: 150, alignment: .leading)
                    .layoutPriority(1)
                GeometryReader { proxy in
                    Capsule().fill(CU.bgFill)
                        .overlay(alignment: .leading) {
                            Capsule().fill(CU.accent)
                                .frame(width: proxy.size.width * min(1, max(0, Double(count) / Double(max(1, maxCount)))))
                        }
                }
                .frame(minWidth: CU.Space.m).frame(height: 6)
                Text(label).font(CU.Font.callout.font).foregroundStyle(CU.textSecondary)
                    .monospacedDigit().lineLimit(1).frame(width: 68, alignment: .trailing)
            }
            .frame(height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(ArtistRowStyle())
        .accessibilityLabel("\(artist.name), rank \(rank), \(label)")
    }

    private func recentSection(_ recent: [RecentArtistListen], all: [RecentArtistListen]) -> some View {
        VStack(alignment: .leading, spacing: CU.Space.s) {
            HStack {
                heading("Recently listened")
                Spacer()
                Button(recentExpanded ? "Show less" : "See all") { recentExpanded.toggle() }
                    .font(CU.Font.callout.font).foregroundStyle(CU.accent).buttonStyle(.plain)
                    .accessibilityLabel(recentExpanded ? "Show recent artist strip" : "See all recently listened artists")
            }
            if recentExpanded {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84, maximum: 84), spacing: CU.Space.m)],
                          alignment: .leading, spacing: CU.Space.m) {
                    ForEach(all, id: \.artistID, content: recentItem)
                }
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: CU.Space.m) {
                        ForEach(recent, id: \.artistID, content: recentItem)
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func recentItem(_ item: RecentArtistListen) -> some View {
        let time = ArtistListRules.relativeTime(item.lastListenedAt, now: now)
        return Button { open(item.artistID) } label: {
            VStack(spacing: CU.Space.xs) {
                portrait(item.artistID, name: item.artist, size: 72)
                    .shadow(color: CU.shadowInk.opacity(0.16), radius: CU.Space.xs, y: 2)
                Text(item.artist).font(CU.Font.callout.font).lineLimit(1)
                if let time {
                    Text(time).font(CU.Font.caption.font).foregroundStyle(CU.textSecondary)
                }
            }
            .frame(width: 84)
            .contentShape(Rectangle())
        }
        .buttonStyle(ArtistRowStyle())
        .accessibilityLabel([item.artist, time].compactMap { $0 }.joined(separator: ", "))
    }

    private func rediscoverSection(_ rediscover: [RediscoverArtist]) -> some View {
        HStack(spacing: CU.Space.m) {
            VStack(alignment: .leading, spacing: CU.Space.xs) {
                Text("Rediscover").font(CU.Font.headline.font).accessibilityAddTraits(.isHeader)
                Text("Loved all-time, quiet for 6+ months").font(CU.Font.callout.font).foregroundStyle(CU.textSecondary)
            }
            .fixedSize()
            ScrollView(.horizontal) {
                HStack(spacing: CU.Space.s) {
                    ForEach(rediscover, id: \.artistID) { item in
                        Button { open(item.artistID) } label: {
                            HStack(spacing: CU.Space.s) {
                                portrait(item.artistID, name: item.artist, size: 28)
                                Text(item.artist).font(CU.Font.body.font).lineLimit(1)
                            }
                            .padding(CU.Space.xs).padding(.trailing, CU.Space.m)
                            .background(CU.content, in: Capsule())
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.artist)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(CU.Space.m)
        .background(CU.bgPanel, in: RoundedRectangle(cornerRadius: CU.Shell.rowRadius))
    }

    private func jumpStrip(_ available: [String], proxy: ScrollViewProxy) -> some View {
        let alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init) + ["#"]
        let letters = alphabet + available.filter { !alphabet.contains($0) }
        let active = jumpedLetter.flatMap { available.contains($0) ? $0 : nil } ?? available.first
        return ScrollView(.horizontal) {
            HStack(spacing: CU.Space.s) {
                ForEach(letters, id: \.self) { initial in
                    let enabled = available.contains(initial)
                    Button(initial) {
                        jumpedLetter = initial
                        proxy.scrollTo(initial, anchor: .top)
                    }
                    .buttonStyle(.plain)
                    .disabled(!enabled)
                    .foregroundStyle(active == initial ? CU.accent : CU.textSecondary)
                    .opacity(enabled ? 1 : 0.45)
                    .frame(minWidth: CU.Space.s)
                    .accessibilityLabel("Jump to \(initial)")
                    .accessibilityAddTraits(active == initial ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
        .font(CU.Font.caption.weighted(.semibold))
    }

    private func indexGrid(_ rows: [LibraryArtist], played: Set<String>) -> some View {
        LazyVGrid(columns: columns, spacing: 0) {
            ForEach(rows, id: \.id) { artist in
                let albumLabel = albums(artist.albumCount)
                let inWindow = played.contains(artist.id)
                Button { open(artist.id) } label: {
                    HStack(spacing: CU.Space.s) {
                        portrait(artist.id, name: artist.name, size: 28)
                        Text(artist.name).font(CU.Font.body.font).lineLimit(1)
                        if inWindow {
                            Circle().fill(CU.accent).frame(width: 6, height: 6).accessibilityHidden(true)
                        }
                        Spacer(minLength: CU.Space.xs)
                        Text(albumLabel).font(CU.Font.callout.font).foregroundStyle(CU.textSecondary).monospacedDigit()
                    }
                    .frame(height: 40)
                    .contentShape(Rectangle())
                }
                .buttonStyle(ArtistRowStyle())
                .overlay(alignment: .bottom) {
                    Rectangle().fill(CU.separator).frame(height: 1).allowsHitTesting(false)
                }
                .accessibilityLabel("\(artist.name), \(albumLabel)\(inWindow ? ", played in this period" : "")")
            }
        }
    }

    private func portrait(_ id: String, name: String, size: CGFloat) -> some View {
        ArtistsTabPortrait(id: hasLibraryIndex ? id : nil, name: name, size: size)
    }

    private func albums(_ count: Int) -> String { "\(count.formatted()) \(count == 1 ? "album" : "albums")" }
    private func playCount(_ count: Int) -> String { "\(count.formatted()) \(count == 1 ? "play" : "plays")" }
}

private struct ArtistsTabPortrait: View {
    let id: String?
    let name: String
    let size: CGFloat
    var imageChanged: ((NSImage?) -> Void)?
    @Environment(\.artwork) private var store
    @State private var image: NSImage?

    var body: some View {
        let hue = LibraryModel.hue(for: name) / 360
        ZStack {
            Circle().fill(LinearGradient(colors: [
                CU.artwork(hue: hue, saturation: 0.62, brightness: 0.78),
                CU.artwork(hue: hue, saturation: 0.74, brightness: 0.37),
            ], startPoint: .topLeading, endPoint: .bottomTrailing))
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Text(name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first).map(String.init).joined().uppercased())
                    .font(CU.title(size * 0.34))
                    .foregroundStyle(CU.onMedia)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .task(id: "\(id ?? name)|\(store?.generation ?? 0)") {
            image = nil
            imageChanged?(nil)
            guard let store else { return }
            let result = if let id { await store.ownedArtistPortrait(id: id) }
                         else { store.cachedArtistImage(artistName: name) }
            guard !Task.isCancelled else { return }
            image = result
            imageChanged?(result)
        }
        .accessibilityHidden(true)
    }
}

private struct ArtistRowStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                if hovered || configuration.isPressed {
                    RoundedRectangle(cornerRadius: CU.Space.s).fill(CU.bgFill)
                }
            }
            .onHover { hovered = $0 }
    }
}
