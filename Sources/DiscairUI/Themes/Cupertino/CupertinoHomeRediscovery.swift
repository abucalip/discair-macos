import DiscairNavidrome
import SwiftUI

/// Rediscover your library (Option D): 4 collage prompt cards + 1 adaptive 6-column album shelf.
/// Mockups: `docs/design/macos-home-rediscovery/mockups.html` (`renderOptionD()`).
struct HomeRediscoverSection: View {
    let state: AppState
    let stacked: Bool
    @Binding var selectedPromptID: String

    var body: some View {
        let albums = state.library.allNavidromeAlbums
        if albums.isEmpty {
            EmptyView()
        } else {
            let now = Date()
            let excluding = Self.newOnShelfAlbumIDs(for: state)
            let cards = HomeRediscovery.promptCards(
                albums: albums,
                excludingNewOnShelf: excluding,
                now: now
            )
            let active = cards.first(where: { $0.id == selectedPromptID }) ?? cards[0]

            VStack(alignment: .leading, spacing: CU.Space.m) {
                HomeShelfHeader(
                    title: "Rediscover your library",
                    subtitle: "Pick a lens to browse, or hit Play to jump right in"
                )

                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: stacked ? 2 : 4),
                    alignment: .leading,
                    spacing: 12
                ) {
                    ForEach(cards) { card in
                        PromptCardView(
                            card: card,
                            isSelected: card.id == active.id,
                            onSelect: { selectedPromptID = card.id },
                            onPlay: {
                                selectedPromptID = card.id
                                state.playAlbums(card.albums.map(HomeCovers.item), shuffle: true)
                            }
                        )
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: CU.Space.s) {
                        Text(active.shelfTitle)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CU.textSecondary)
                        Spacer(minLength: CU.Space.s)
                        if !active.albums.isEmpty {
                            Button("Shuffle these \(active.albums.count)") {
                                state.playAlbums(active.albums.map(HomeCovers.item), shuffle: true)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CU.accentStrong)
                        }
                    }

                    if active.albums.isEmpty {
                        Text("No albums match this lens yet.")
                            .font(.system(size: 13))
                            .foregroundStyle(CU.textSecondary)
                    } else {
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: CU.Space.m, alignment: .top), count: stacked ? 3 : 6),
                            alignment: .leading,
                            spacing: CU.Space.m
                        ) {
                            ForEach(active.albums) { album in
                                let item = HomeCovers.item(album)
                                let status = HomeRediscovery.shelfAlbumStatus(album, promptID: active.id, now: now)
                                RediscoveryShelfTile(
                                    album: item,
                                    status: status,
                                    onOpen: { state.open(album: item) },
                                    onPlay: { state.playAlbum(item) }
                                )
                            }
                        }
                    }
                }
                .padding(.top, CU.Space.xs)
            }
            .accessibilityElement(children: .contain)
        }
    }

    static func newOnShelfAlbumIDs(for state: AppState) -> Set<String> {
        let d = state.homeDashboard
        let byID = Dictionary(state.library.allNavidromeAlbums.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let arrivals = d.notice == .librarianUnreachable ? [] : d.arrivals
        var dates: [String: Date] = [:]
        for case let .arrived(id, _, _) in arrivals {
            if let created = byID[id]?.created, let date = HomeScreen.parseDate(created) { dates[id] = date }
        }
        let tiles = HomeScreen.shelfTiles(
            arrivals: arrivals,
            recentlyAdded: d.recentlyAdded.compactMap { byID[$0] },
            arrivedDates: dates
        )
        var ids = Set<String>()
        for tile in tiles {
            switch tile {
            case let .arrived(albumID, _, _, _), let .added(albumID, _, _, _):
                ids.insert(albumID)
            case .job, .radio:
                break
            }
        }
        return ids
    }
}

private struct PromptCardView: View {
    let card: HomeRediscovery.PromptCard
    let isSelected: Bool
    let onSelect: () -> Void
    let onPlay: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onSelect) {
                HStack(spacing: 12) {
                    PromptCollage(covers: card.covers)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(card.title)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(CU.text)
                            .lineLimit(1)
                        Text(card.subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(CU.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(card.title), \(card.subtitle)")
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            Button(action: onPlay) {
                Image(systemName: "play.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isSelected ? CU.onAccent : CU.text)
                    .frame(width: 28, height: 28)
                    .background(isSelected ? CU.accent : CU.bgFill, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(card.albums.isEmpty)
            .opacity(card.albums.isEmpty ? 0.45 : 1)
            .accessibilityLabel("Play \(card.title)")
        }
        .padding(12)
        .background(CU.bgPanel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isSelected ? CU.accent : Color.clear, lineWidth: 2)
        )
        .environment(\.cuInPanel, true)
    }
}

private struct PromptCollage: View {
    let covers: [NavidromeAlbum]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                cell(0)
                cell(1)
            }
            HStack(spacing: 0) {
                cell(2)
                cell(3)
            }
        }
        .frame(width: 48, height: 48)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .shadow(color: CU.shadowInk.opacity(0.16), radius: 12, y: 4)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func cell(_ index: Int) -> some View {
        if covers.indices.contains(index) {
            CoverView(album: HomeCovers.item(covers[index]), px: 120)
                .frame(width: 24, height: 24)
                .clipped()
        } else {
            Rectangle()
                .fill(CU.bgFillOnPanel)
                .frame(width: 24, height: 24)
        }
    }
}

private struct RediscoveryShelfTile: View {
    let album: AlbumItem
    let status: String
    let onOpen: () -> Void
    let onPlay: () -> Void

    @State private var isHovered = false

    var body: some View {
        HomeShelfTile(
            cover: album,
            title: album.title,
            artist: album.artist,
            status: status,
            statusColor: CU.accentStrong,
            label: HomeScreen.tileLabel(title: album.title, artist: album.artist, status: status),
            action: onOpen,
            overlay: { EmptyView() },
            accessory: {
                GeometryReader { g in
                    Button(action: onPlay) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CU.onAccent)
                            .frame(width: 32, height: 32)
                            .background(CU.accent, in: Circle())
                            .shadow(color: CU.shadowInk.opacity(0.25), radius: 6, y: 2)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play \(album.title)")
                    .opacity(isHovered ? 1 : 0)
                    .animation(.easeInOut(duration: 0.15), value: isHovered)
                    .position(x: g.size.width - 8 - 16, y: g.size.width - 8 - 16)
                }
                .aspectRatio(1, contentMode: .fit)
            }
        )
        .onHover { isHovered = $0 }
    }
}

/// Artists you haven't visited (Option C, Module 1): 6-up circular artist portraits with owned-mix play.
/// Mockups: `docs/design/macos-home-rediscovery/mockups.html` (`renderOptionC()`).
struct HomeUnvisitedArtistsSection: View {
    let state: AppState
    let stacked: Bool

    var body: some View {
        let artists = HomeRediscovery.unvisitedArtists(
            albums: state.library.allNavidromeAlbums,
            now: Date()
        )
        if artists.isEmpty {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: CU.Space.m) {
                HomeShelfHeader(
                    title: "Artists you haven't visited",
                    subtitle: "Tap to start an owned mix",
                    buttonTitle: "All artists"
                ) {
                    state.libraryTab = .artists
                    state.screen = .library
                }

                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: CU.Space.m, alignment: .top), count: stacked ? 3 : 6),
                    alignment: .leading,
                    spacing: CU.Space.m
                ) {
                    ForEach(artists) { artist in
                        UnvisitedArtistTile(
                            artist: artist,
                            onOpen: { state.openArtist(named: artist.name) },
                            onPlay: { state.playAlbums(artist.albums.map(HomeCovers.item), shuffle: true) }
                        )
                    }
                }
            }
            .accessibilityElement(children: .contain)
        }
    }
}

private struct UnvisitedArtistTile: View {
    let artist: HomeRediscovery.UnvisitedArtist
    let onOpen: () -> Void
    let onPlay: () -> Void

    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .center, spacing: 6) {
            ZStack {
                Button(action: onOpen) {
                    CoverView(album: HomeCovers.item(artist.representativeAlbum), px: 240)
                        .clipShape(Circle())
                        .shadow(color: CU.shadowInk.opacity(0.16), radius: 12, y: 4)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(artist.name), \(artist.status)")

                ZStack {
                    Circle()
                        .fill(Color.black.opacity(0.35))
                        .allowsHitTesting(false)
                    Button(action: onPlay) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(CU.onAccent)
                            .frame(width: 36, height: 36)
                            .background(CU.accent, in: Circle())
                            .shadow(color: CU.shadowInk.opacity(0.25), radius: 6, y: 2)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play \(artist.name) mix")
                }
                .opacity(isHovered ? 1 : 0)
                .animation(.easeInOut(duration: 0.15), value: isHovered)
            }
            .padding(.horizontal, 4)
            .onHover { isHovered = $0 }

            Button(action: onOpen) {
                VStack(alignment: .center, spacing: 2) {
                    Text(artist.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CU.text)
                        .lineLimit(1)
                    Text(artist.status)
                        .font(.system(size: 11))
                        .foregroundStyle(CU.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
    }
}

/// Songs from the back catalog (Option C, Module 2): 2-column song list (6 tracks) with reason pills,
/// Play, `+ Queue`, `Re-roll`, and `Play all 6`.
/// Mockups: `docs/design/macos-home-rediscovery/mockups.html` (`renderOptionC()`).
struct HomeBackCatalogSongsSection: View {
    let state: AppState
    let stacked: Bool

    @State private var songSeed = 0

    var body: some View {
        let songs = HomeRediscovery.backCatalogSongs(
            songs: state.library.allNavidromeSongs,
            randomSongs: state.library.randomSongs,
            seed: songSeed,
            now: Date()
        )
        if songs.isEmpty {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: CU.Space.m) {
                header(songs: songs)

                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: stacked ? 1 : 2),
                    alignment: .leading,
                    spacing: 10
                ) {
                    ForEach(songs) { entry in
                        BackCatalogSongRow(
                            entry: entry,
                            onPlay: { state.player.play([PlayerModel.item(entry.song)], startAt: 0) },
                            onQueue: { state.player.addToQueue(PlayerModel.item(entry.song)) }
                        )
                    }
                }
            }
            .accessibilityElement(children: .contain)
        }
    }

    @ViewBuilder
    private func header(songs: [HomeRediscovery.BackCatalogSong]) -> some View {
        let controls = HStack(spacing: 8) {
            Button {
                songSeed &+= 1
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "shuffle")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Re-roll")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(CU.text)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(CU.bgFill, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Re-roll back catalog songs")

            Button {
                state.player.play(songs.map { PlayerModel.item($0.song) }, startAt: 0)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10, weight: .semibold))
                    Text("Play all \(songs.count)")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(CU.onAccent)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(CU.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play all \(songs.count) back catalog songs")
        }

        if stacked {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Songs from the back catalog")
                        .font(.system(size: 17, weight: .bold))
                        .tracking(-0.1)
                        .foregroundStyle(CU.text)
                        .accessibilityAddTraits(.isHeader)
                    Text("Mix of faded favorites, 2–3 mo additions & random pulls")
                        .cu(CU.Font.callout)
                        .foregroundStyle(CU.textSecondary)
                        .lineLimit(1)
                }
                controls
            }
        } else {
            HStack(alignment: .center, spacing: CU.Space.s) {
                HStack(alignment: .firstTextBaseline, spacing: CU.Space.s) {
                    Text("Songs from the back catalog")
                        .font(.system(size: 17, weight: .bold))
                        .tracking(-0.1)
                        .foregroundStyle(CU.text)
                        .accessibilityAddTraits(.isHeader)
                    Text("Mix of faded favorites, 2–3 mo additions & random pulls")
                        .cu(CU.Font.callout)
                        .foregroundStyle(CU.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: CU.Space.s)
                controls
            }
        }
    }
}

private struct BackCatalogSongRow: View {
    let entry: HomeRediscovery.BackCatalogSong
    let onPlay: () -> Void
    let onQueue: () -> Void

    @State private var isHovered = false

    private var subtitle: String {
        let parts = [entry.song.artist, entry.song.album]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? "Unknown artist" : parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onPlay) {
                HStack(spacing: 12) {
                    ZStack {
                        CoverView(album: HomeCovers.item(entry.song), px: 120)
                            .frame(width: 40, height: 40)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.black.opacity(0.4))
                            .overlay {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                            .opacity(isHovered ? 1 : 0)
                            .animation(.easeInOut(duration: 0.15), value: isHovered)
                    }
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.song.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CU.text)
                            .lineLimit(1)
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(CU.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play \(entry.song.title) by \(entry.song.artist ?? "Unknown artist")")

            HStack(spacing: 8) {
                Text(entry.reason)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(CU.accentStrong)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(CU.accentTint, in: Capsule())

                Button(action: onQueue) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(CU.text)
                        .frame(width: 28, height: 28)
                        .background(CU.bgFillOnPanel, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add \(entry.song.title) to queue")
            }
        }
        .padding(10)
        .background(CU.bgPanel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .environment(\.cuInPanel, true)
        .onHover { isHovered = $0 }
    }
}

/// Crate digger (Option B, Right Bento): 4 random album pulls from deeper in the library with 1-click Re-roll.
/// Mockups: `docs/design/macos-home-rediscovery/mockups.html` (`renderOptionB()`).
struct HomeCrateDiggerSection: View {
    let state: AppState
    let selectedPromptID: String

    @State private var crateSeed = 0

    var body: some View {
        let albums = state.library.allNavidromeAlbums
        if albums.isEmpty {
            EmptyView()
        } else {
            let now = Date()
            let newOnShelfIDs = HomeRediscoverSection.newOnShelfAlbumIDs(for: state)
            let cards = HomeRediscovery.promptCards(
                albums: albums,
                excludingNewOnShelf: newOnShelfIDs,
                now: now
            )
            let activeCard = cards.first(where: { $0.id == selectedPromptID }) ?? cards.first
            let activeShelfIDs = Set(activeCard?.albums.map(\.id) ?? [])
            let crates = HomeRediscovery.crateDiggerAlbums(
                albums: albums,
                excluding: newOnShelfIDs.union(activeShelfIDs),
                seed: crateSeed,
                now: now
            )

            if crates.isEmpty {
                EmptyView()
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .center, spacing: CU.Space.s) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("CRATE DIGGER")
                                .font(.system(size: 11, weight: .bold))
                                .tracking(0.6)
                                .foregroundStyle(CU.textSecondary)
                            Text("Random pulls from the shelves")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(CU.text)
                                .accessibilityAddTraits(.isHeader)
                        }
                        Spacer(minLength: CU.Space.s)
                        Button {
                            crateSeed &+= 1
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "shuffle")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("Re-roll")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(CU.text)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(CU.bgFillOnPanel, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Re-roll crate digger albums")
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(crates) { entry in
                            let item = HomeCovers.item(entry.album)
                            CrateDiggerRow(
                                item: item,
                                metadata: entry.metadata,
                                onOpen: { state.open(album: item) },
                                onPlay: { state.playAlbum(item) }
                            )
                        }
                    }
                }
                .padding(20)
                .background(CU.bgPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .environment(\.cuInPanel, true)
                .accessibilityElement(children: .contain)
            }
        }
    }
}

private struct CrateDiggerRow: View {
    let item: AlbumItem
    let metadata: String
    let onOpen: () -> Void
    let onPlay: () -> Void

    @State private var isHovered = false

    private var accessibilityLabel: String {
        metadata.isEmpty
            ? "\(item.title) by \(item.artist)"
            : "\(item.title) by \(item.artist), \(metadata)"
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    CoverView(album: item, px: 120)
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .shadow(color: CU.shadowInk.opacity(0.16), radius: 12, y: 4)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CU.text)
                            .lineLimit(1)
                        Text(item.artist)
                            .font(.system(size: 11))
                            .foregroundStyle(CU.textSecondary)
                            .lineLimit(1)
                        if !metadata.isEmpty {
                            Text(metadata)
                                .font(.system(size: 10))
                                .foregroundStyle(CU.textTertiary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibilityLabel)

            Button(action: onPlay) {
                Image(systemName: "play.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(CU.onAccent)
                    .frame(width: 32, height: 32)
                    .background(CU.accent, in: Circle())
            }
            .buttonStyle(.plain)
            .opacity(isHovered ? 1 : 0)
            .animation(.easeInOut(duration: 0.15), value: isHovered)
            .accessibilityLabel("Play \(item.title)")
        }
        .padding(8)
        .background(
            isHovered ? CU.bgFillOnPanel : Color.clear,
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .onHover { isHovered = $0 }
    }
}

/// Heavy rotation, gone quiet (Option B, Left Bento): spotlight card for 1 faded favorite
/// plus up to 3 compact runner-up rows.
/// Mockups: `docs/design/macos-home-rediscovery/mockups.html` (`renderOptionB()`).
struct HomeFadedFavoritesSection: View {
    let state: AppState

    var body: some View {
        let albums = state.library.allNavidromeAlbums
        if albums.isEmpty {
            EmptyView()
        } else {
            let spots = HomeRediscovery.fadedFavorites(albums: albums, serverItems: state.fadedFavorites, now: Date())
            if let spotlight = spots.first {
                let spotlightItem = HomeCovers.item(spotlight.album)
                let runnersUp = Array(spots.dropFirst())

                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .center, spacing: CU.Space.s) {
                        Text("HEAVY ROTATION, GONE QUIET")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(CU.accentStrong)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: CU.Space.s)
                        if !spotlight.quietAgo.isEmpty {
                            Text(spotlight.quietAgo)
                                .font(.system(size: 12))
                                .foregroundStyle(CU.textSecondary)
                        }
                    }

                    HStack(alignment: .center, spacing: 16) {
                        Button {
                            state.open(album: spotlightItem)
                        } label: {
                            CoverView(album: spotlightItem, px: 240)
                                .frame(width: 96, height: 96)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .shadow(color: CU.shadowInk.opacity(0.16), radius: 12, y: 4)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Open \(spotlightItem.title)")

                        VStack(alignment: .leading, spacing: 4) {
                            Button {
                                state.open(album: spotlightItem)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(spotlightItem.title)
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundStyle(CU.text)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Text(spotlight.spotlightSubtitle)
                                        .font(.system(size: 12))
                                        .foregroundStyle(CU.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(spotlightItem.title), \(spotlight.spotlightSubtitle)")

                            HStack(spacing: 8) {
                                Button {
                                    state.playAlbum(spotlightItem)
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "play.fill")
                                            .font(.system(size: 11, weight: .semibold))
                                        Text("Play album")
                                            .font(.system(size: 12, weight: .semibold))
                                    }
                                    .foregroundStyle(CU.onAccent)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 6)
                                    .background(CU.accent, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Play \(spotlightItem.title)")

                                Button {
                                    state.queueAlbum(spotlightItem)
                                } label: {
                                    Text("Queue")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(CU.text)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(CU.bgFillOnPanel, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Queue \(spotlightItem.title)")
                            }
                            .padding(.top, 8)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if !runnersUp.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Rectangle()
                                .fill(CU.separator)
                                .frame(height: 1)

                            Text("Also quiet lately")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(CU.textSecondary)
                                .padding(.top, 4)

                            ForEach(runnersUp) { entry in
                                let item = HomeCovers.item(entry.album)
                                FadedFavoriteRunnerUpRow(
                                    item: item,
                                    subtitle: entry.subtitle,
                                    onOpen: { state.open(album: item) },
                                    onPlay: { state.playAlbum(item) }
                                )
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                .padding(20)
                .background(CU.bgPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .environment(\.cuInPanel, true)
                .accessibilityElement(children: .contain)
            } else {
                EmptyView()
            }
        }
    }
}

private struct FadedFavoriteRunnerUpRow: View {
    let item: AlbumItem
    let subtitle: String
    let onOpen: () -> Void
    let onPlay: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onOpen) {
                HStack(spacing: 10) {
                    CoverView(album: item, px: 96)
                        .frame(width: 32, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CU.text)
                            .lineLimit(1)
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(CU.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(item.title), \(subtitle)")

            Button(action: onPlay) {
                Image(systemName: "play.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(CU.text)
                    .frame(width: 28, height: 28)
                    .background(CU.bgFillOnPanel, in: Circle())
            }
            .buttonStyle(.plain)
            .opacity(isHovered ? 1 : 0.7)
            .animation(.easeInOut(duration: 0.15), value: isHovered)
            .accessibilityLabel("Play \(item.title)")
        }
        .padding(.vertical, 4)
        .onHover { isHovered = $0 }
    }
}
