import DiscairCore
import DiscairLibrarian
import SwiftUI

private enum GenreLayout {
    static let bannerHeight: CGFloat = 260
    static let span = bannerHeight - CupertinoArtistLayout.compactHeight
    static let artistSize: CGFloat = 120
    static let artistLimit = 7
    static let mosaicColumns = 6
    static let mosaicRows = 2
}

struct CupertinoGenreBanner: View {
    let state: AppState
    let genre: LibraryGenre
    let model: GenreModel
    let heroScroll: HeroScrollState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var playable: [GenrePage.Album] {
        model.page?.sections.albums.items.filter { $0.owned } ?? []
    }

    var body: some View {
        let progress = CupertinoArtistLayout.progress(offset: heroScroll.offset, reduceMotion: reduceMotion, span: GenreLayout.span)
        let height = GenreLayout.bannerHeight - GenreLayout.span * progress
        let leading = CupertinoArtistLayout.heroLeadingInset - CU.Shell.sidebarReduction(compact: state.sidebarCompact)
        let trailing = CU.Space.xl + CupertinoWindow.trailingPanelWidth(for: state)
        ZStack(alignment: .topLeading) {
            mosaic
                .overlay {
                    LinearGradient(colors: [CU.shadowInk.opacity(0.85), CU.shadowInk.opacity(0.15)],
                                   startPoint: .leading, endPoint: .trailing)
                }
                .frame(height: height)
                .clipped()
                .heroBottomFade(progress: progress)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            if progress > 0.5 {
                CupertinoCompactHero(backTitle: "Genres", title: genre.name, back: state.closeGenre,
                                     play: playable.isEmpty ? nil : { play(shuffle: false) },
                                     picture: { GenreArtwork(name: genre.name, coverID: playable.first?.id, pixels: 72) },
                                     trailingInset: trailing, leadingInset: leading)
            } else {
                VStack(alignment: .leading, spacing: CU.Space.xs) {
                    BackButton(title: "Genres", onDark: true, action: state.closeGenre)
                    Text("GENRE").font(CU.Font.eyebrow.font).tracking(CU.Font.eyebrow.tracking)
                    Text(genre.name)
                        .font(CU.title(60)).lineLimit(1).minimumScaleFactor(0.5)
                        .accessibilityAddTraits(.isHeader)
                    Text(stats).font(CU.Font.callout.font).foregroundStyle(CU.onMedia.opacity(0.85))
                    HStack(spacing: CU.Space.s) {
                        Button { play(shuffle: false) } label: { Label("Play", systemImage: "play.fill") }
                            .buttonStyle(CapsuleButtonStyle(primary: true))
                        Button { play(shuffle: true) } label: { Label("Shuffle", systemImage: "shuffle") }
                            .buttonStyle(CapsuleButtonStyle(translucent: true))
                    }
                    .disabled(playable.isEmpty)
                    .padding(.top, CU.Space.xs)
                }
                .foregroundStyle(CU.onMedia)
                .padding(.leading, leading).padding(.trailing, trailing).padding(.top, CU.Shell.contentTop)
                .opacity(1 - 2 * progress)
                .allowsHitTesting(progress < 0.5)
                .accessibilityHidden(progress == 0.5)
            }
        }
        .frame(height: height, alignment: .top)
        .clipped()
    }

    private var stats: String {
        var parts = [genreCount(genre.albumCount, "album"), genreCount(genre.songCount, "track")]
        if model.page != nil { parts.append(genreCount(model.artists.count, "artist")) }
        return parts.joined(separator: " · ")
    }

    private var mosaic: some View {
        let covers = Array(playable.filter { $0.id != nil }.prefix(GenreLayout.mosaicColumns * GenreLayout.mosaicRows))
        return GeometryReader { geometry in
            let width = geometry.size.width / CGFloat(GenreLayout.mosaicColumns)
            let height = GenreLayout.bannerHeight / CGFloat(GenreLayout.mosaicRows)
            if covers.isEmpty {
                GenreArtwork(name: genre.name, coverID: nil, pixels: 0)
            } else {
                VStack(spacing: 0) {
                    ForEach(0..<GenreLayout.mosaicRows, id: \.self) { row in
                        HStack(spacing: 0) {
                            ForEach(0..<GenreLayout.mosaicColumns, id: \.self) { column in
                                let album = covers[(row * GenreLayout.mosaicColumns + column) % covers.count]
                                GenreArtwork(name: album.name, coverID: album.id, pixels: 300)
                                    .frame(width: width, height: height)
                            }
                        }
                    }
                }
            }
        }
    }

    private func play(shuffle: Bool) {
        state.playAlbums(playable.map(\.genreAlbumItem), shuffle: shuffle)
    }
}

struct CupertinoGenre: View {
    let state: AppState
    let genre: LibraryGenre
    @Bindable var model: GenreModel
    let heroScroll: HeroScrollState
    @State private var expandedArtists = false
    @State private var retry = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CU.Space.l) {
                Color.clear.frame(height: GenreLayout.span)
                if let page = model.page {
                    if let maqam = page.capabilities.maqamInfo {
                        MaqamKnowledgeCard(maqam: maqam) { neighbor in
                            state.open(genre: LibraryGenre(name: neighbor.name, tag: neighbor.genreTag))
                        }
                    }
                    if !model.artists.isEmpty { artists }
                    albums
                } else if model.phase == .failed {
                    if state.libraryBrowse.client == nil {
                        Text("Connect to Librarian in Settings to browse genres.")
                    } else {
                        CUErrorLine(message: (model.error as? DiscairError)?.summary ?? "Could not load this genre.")
                        Button("Try again") { retry += 1 }
                    }
                } else {
                    ProgressView().controlSize(.small).accessibilityLabel("Loading genre")
                }
            }
            .padding(.horizontal, CU.Space.xl)
            .padding(.trailing, CupertinoWindow.trailingPanelWidth(for: state))
            .pageBottomClearance()
        }
        .scrollEdgeEffectStyle(.hard, for: .top)
        .reportsHeroOffset(.constant(0), scrollState: heroScroll, span: GenreLayout.span)
        .task(id: [state.libraryBrowse.connection, retry]) {
            await model.load(tag: genre.tag)
        }
    }

    private var artists: some View {
        let all = model.artists
        return VStack(alignment: .leading, spacing: CU.Space.m) {
            HStack {
                heading("Top artists")
                Spacer()
                if all.count > GenreLayout.artistLimit {
                    Button(expandedArtists ? "Show less" : "See all \(all.count.formatted())") {
                        expandedArtists.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(CU.Font.callout.font)
                    .foregroundStyle(CU.accent)
                }
            }
            if expandedArtists {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: GenreLayout.artistSize), spacing: CU.Space.m, alignment: .top)],
                          alignment: .leading, spacing: CU.Space.m) {
                    ForEach(all, id: \.genreIdentity) { artist in artistTile(artist) }
                }
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: CU.Space.m) {
                        ForEach(all.prefix(GenreLayout.artistLimit), id: \.genreIdentity) { artist in artistTile(artist) }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func artistTile(_ artist: GenrePage.Artist) -> some View {
        let count = artist.albumCount ?? model.page?.sections.albums.items.count { $0.owned && $0.artistKey == artist.key } ?? 0
        let item = ArtistItem(id: ArtistItem.catalogArtist(named: artist.name).id, remoteID: artist.owned ? artist.id : nil,
                              name: artist.name, albumCount: count, musicBrainzID: artist.mbid, artistKey: artist.key)
        return Button { state.open(artist: item, owned: artist.owned) } label: {
            VStack(spacing: CU.Space.xs) {
                GenreArtwork(name: artist.name, coverID: artist.owned ? artist.coverID : nil, pixels: 240)
                    .frame(width: GenreLayout.artistSize, height: GenreLayout.artistSize)
                    .clipShape(Circle())
                    .saturation(artist.owned ? 1 : 0)
                    .opacity(artist.owned ? 1 : 0.45)
                    .accessibilityHidden(true)
                Text(artist.name).font(CU.Font.headline.font).foregroundStyle(CU.text).lineLimit(1)
                Text(artist.owned ? genreCount(count, "album") : "Not in library")
                    .font(CU.Font.caption.font).foregroundStyle(CU.textSecondary)
            }
            .frame(width: GenreLayout.artistSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var albums: some View {
        let visible = model.albums.filter {
            $0.owned || !state.acquisition.dismissed.contains(AcquisitionModel.key(artist: $0.artist, title: $0.name))
        }
        return VStack(alignment: .leading, spacing: CU.Space.m) {
            ViewThatFits(in: .horizontal) {
                HStack { heading("Albums"); Spacer(minLength: CU.Space.m); albumControls }
                VStack(alignment: .leading, spacing: CU.Space.s) { heading("Albums"); albumControls }
            }
            if model.isPartial {
                HStack(spacing: CU.Space.s) {
                    Text("Some sources did not answer in time").foregroundStyle(CU.textSecondary)
                    Button("Retry") { retry += 1 }.buttonStyle(.plain).foregroundStyle(CU.accent)
                }
                .font(CU.Font.caption.font)
            }
            if visible.isEmpty {
                Text(model.albumFilter == .inLibrary ? "No albums in your library." : "No albums found.")
                    .font(CU.Font.body.font).foregroundStyle(CU.textSecondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: CU.Space.m, alignment: .top)],
                          alignment: .leading, spacing: CU.Space.m) {
                    ForEach(visible, id: \.genreIdentity) { album in
                        GenreAlbumTile(state: state, album: album)
                    }
                }
            }
        }
    }

    private var albumControls: some View {
        HStack(spacing: CU.Space.s) {
            CUSegmented([(.inLibrary, "In library"), (.all, "All")], selection: $model.albumFilter, accessibilityName: "Album filter")
            CUSegmented([(.popular, "Popular"), (.year, "Year"), (.alphabetical, "A–Z")],
                        selection: $model.albumSort, accessibilityName: "Album sort")
        }
        .fixedSize()
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(CU.Font.title2.font).tracking(CU.Font.title2.tracking).accessibilityAddTraits(.isHeader)
    }
}

struct MaqamKnowledgeCard: View {
    let maqam: GenrePage.MaqamInfo
    let onSelectNeighbor: (GenrePage.MaqamInfo.ModulationNeighbor) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: CU.Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: CU.Space.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(maqam.name)
                        .font(CU.Font.title2.font)
                        .foregroundStyle(CU.text)
                    if let ar = maqam.nameAr, !ar.isEmpty {
                        Text(ar)
                            .font(CU.Font.headline.font)
                            .foregroundStyle(CU.textSecondary)
                    }
                }
                Spacer()
                if let raw = maqam.url, let link = URL(string: raw) {
                    Link("DiArMaqAr", destination: link)
                        .font(CU.Font.caption.font)
                        .foregroundStyle(CU.accent)
                }
            }

            if let tuning = maqam.tuningSystem {
                HStack(spacing: CU.Space.s) {
                    Text("Tuning:").font(CU.Font.caption.font).foregroundStyle(CU.textSecondary)
                    Text(tuning.name).font(CU.Font.caption.font).foregroundStyle(CU.text)
                    if let note = maqam.startingNote, !note.isEmpty {
                        Text("· \(note)").font(CU.Font.caption.font).foregroundStyle(CU.textSecondary)
                    }
                }
            }

            if !maqam.ascendingAjnas.isEmpty || !maqam.descendingAjnas.isEmpty {
                VStack(alignment: .leading, spacing: CU.Space.xs) {
                    if !maqam.ascendingAjnas.isEmpty {
                        ajnasRow(label: "Ascending ajnās", items: maqam.ascendingAjnas)
                    }
                    if !maqam.descendingAjnas.isEmpty {
                        ajnasRow(label: "Descending ajnās", items: maqam.descendingAjnas)
                    }
                }
            }

            if !maqam.modulationNeighbors.isEmpty {
                VStack(alignment: .leading, spacing: CU.Space.xs) {
                    Text("Modulation neighbors")
                        .font(CU.Font.caption.font)
                        .foregroundStyle(CU.textSecondary)
                    ScrollView(.horizontal) {
                        HStack(spacing: CU.Space.xs) {
                            ForEach(maqam.modulationNeighbors) { neighbor in
                                Button {
                                    onSelectNeighbor(neighbor)
                                } label: {
                                    Text(neighbor.name)
                                        .font(CU.Font.caption.font)
                                        .foregroundStyle(CU.text)
                                        .padding(.horizontal, CU.Space.s)
                                        .padding(.vertical, 4)
                                        .background(.quaternary, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
        }
        .padding(CU.Space.m)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Maqām knowledge card for \(maqam.name)")
    }

    private func ajnasRow(label: String, items: [GenrePage.MaqamInfo.Jins]) -> some View {
        HStack(spacing: CU.Space.xs) {
            Text("\(label):")
                .font(CU.Font.caption.font)
                .foregroundStyle(CU.textSecondary)
            ForEach(items) { jins in
                Text(jins.name)
                    .font(CU.Font.caption.font)
                    .foregroundStyle(CU.text)
                    .padding(.horizontal, CU.Space.xs)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }
        }
    }
}

private struct GenreAlbumTile: View {
    let state: AppState
    let album: GenrePage.Album
    @State private var hovering = false

    var body: some View {
        let item = album.genreAlbumItem
        VStack(alignment: .leading, spacing: CU.Space.xs) {
            Button { state.open(album: item) } label: {
                VStack(alignment: .leading, spacing: CU.Space.xs) {
                    cover
                    Text(album.name).font(CU.Font.headline.font).foregroundStyle(CU.text).lineLimit(1)
                    Text(item.line([item.artist, item.yearText])).font(CU.Font.callout.font)
                        .foregroundStyle(CU.textSecondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let attribution = album.attribution, !attribution.isEmpty {
                Text(attribution).font(CU.Font.caption.font).foregroundStyle(CU.textSecondary)
            }
        }
        .overlay(alignment: .top) {
            if hovering && canAcquire {
                HStack(spacing: CU.Space.s) { acquisitionButtons }
                    .font(CU.Font.caption.font)
                    .buttonStyle(.plain)
                    .foregroundStyle(CU.onMedia)
                    .padding(CU.Space.s)
                    .background(CU.shadowInk.opacity(CUQualityBadge.onMediaBackgroundOpacity),
                                in: RoundedRectangle(cornerRadius: CUSegmentedSpec.trackRadius))
                    .padding(.top, CU.Space.s)
            }
        }
        .onHover { hovering = $0 }
        .contextMenu { if canAcquire { acquisitionButtons } }
    }

    private var canAcquire: Bool { !album.owned && album.releaseGroupMBID?.isEmpty == false }

    private var cover: some View {
        Color.clear.aspectRatio(1, contentMode: .fit)
            .overlay {
                GenreArtwork(name: album.name, coverID: album.owned ? album.id : nil, pixels: 320)
                    .saturation(album.owned ? 1 : 0)
                    .opacity(album.owned ? 1 : 0.45)
            }
            .overlay(alignment: .bottomLeading) {
                if !album.owned {
                    CUQualityBadge(text: "Not in library", surface: .onMedia).padding(CU.Space.s)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: CUSegmentedSpec.trackRadius, style: .continuous))
    }

    @ViewBuilder private var acquisitionButtons: some View {
        Button("Get") { state.actions.get(album: album.genreAlbumItem) }
        Button("Save") { state.actions.save(album: album.genreAlbumItem) }
        Button("Not for me") { state.actions.notForMe(album: album.genreAlbumItem) }
    }
}

struct GenreArtwork: View {
    let name: String
    let coverID: String?
    var pixels = 300
    var size: OwnedArtworkSize?

    var body: some View {
        let hue = LibraryModel.hue(for: name) / 360
        LinearGradient(colors: [CU.artwork(hue: hue, saturation: 0.46, brightness: 0.72),
                                CU.artwork(hue: hue, saturation: 0.68, brightness: 0.38)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                if let coverID, let url = genreArtworkURL(coverID) {
                    ArtworkImage(album: AlbumItem(id: 0, title: name, artist: "", year: 0, genre: "", format: "",
                                                  owned: true, hue: 0, ownedArtworkURL: url), px: pixels, ownedSize: size)
                }
            }
            .clipped()
    }
}

private extension GenrePage.Artist {
    var genreIdentity: String { owned ? "owned:" + (id ?? key) : key }
}

extension GenrePage.Album {
    var genreIdentity: String { owned ? "owned:" + (id ?? key) : key }

    var genreAlbumItem: AlbumItem {
        let prefix = artistKey + "/"
        let albumKey = key.hasPrefix(prefix) ? String(key.dropFirst(prefix.count)) : LibrarianClient.artistRouteKey(name)
        return AlbumItem(id: genreIdentity.hashValue & Int.max, title: name, artist: artist, year: year ?? 0, genre: "", format: "",
                         owned: owned, hue: LibraryModel.hue(for: name), remoteID: owned ? id : nil,
                         ownedArtworkURL: owned ? id.flatMap(genreArtworkURL) : nil, releaseGroupMBID: releaseGroupMBID,
                         albumPageKeys: AlbumPageKeys(artist: artistKey, album: albumKey))
    }
}

private func genreArtworkURL(_ id: String) -> URL? {
    var components = URLComponents()
    components.path = "/api/owned/artwork/\(id)"
    return components.url
}

func genreCount(_ count: Int, _ noun: String) -> String {
    "\(count.formatted()) \(noun)\(count == 1 ? "" : "s")"
}
