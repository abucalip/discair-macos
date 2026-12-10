import DiscairLibrarian
import SwiftUI

/// Album: artwork, bold sans title, red artist name, large Play capsule, zebra track table; the missing song is a
/// dashed row with its own Get. Mockup: `R.cupertino.album`.
/// The album's header sits on the blurred cover, edge to edge under the sidebar and toolbar like the artist page; only
/// the songs and the lists below it scroll.
struct CupertinoAlbumBanner: View {
    let state: AppState
    /// Scroll offset of the page below; the banner shrinks with it.
    var offset: CGFloat = 0
    var heroScroll: HeroScrollState? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let a = state.selectedAlbum
        let coverAlbum: AlbumItem = {
            guard a.releaseGroupMBID == nil, let rg = state.related.releaseGroupMBID else { return a }
            var copy = a
            copy.releaseGroupMBID = rg
            return copy
        }()
        let tracks = state.library.tracks
        let missingCount = tracks.count(where: { !$0.owned })
        let owned = tracks.count - missingCount
        let h = a.hue / 360
        let p = CupertinoArtistLayout.progress(offset: heroScroll?.offset ?? offset, reduceMotion: reduceMotion)
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
            CU.artwork(hue: h, saturation: 0.45, brightness: 0.45)
            RadialGradient(colors: [CU.artwork(hue: h, saturation: 0.6, brightness: 0.9).opacity(0.95), .clear],
                           center: UnitPoint(x: 0.2, y: 0.1), startRadius: 0, endRadius: 800)
            RadialGradient(colors: [CU.artwork(hue: (h + 0.1).truncatingRemainder(dividingBy: 1), saturation: 0.7, brightness: 0.6).opacity(0.9), .clear],
                           center: UnitPoint(x: 0.9, y: 0.9), startRadius: 0, endRadius: 700)
            if a.hasArtwork { BlurredArtwork(album: coverAlbum, px: 300, radius: 24); CU.shadowInk.opacity(0.12) }
            LinearGradient(colors: [CU.shadowInk.opacity(0.0), CU.shadowInk.opacity(0.4)], startPoint: .top, endPoint: .bottom)
            }
            .frame(height: CupertinoArtistLayout.bannerHeight)
            .frame(maxWidth: .infinity, alignment: .top)
            .frame(height: CupertinoArtistLayout.height(progress: p), alignment: .top)
            .clipped()
            .heroBottomFade(progress: p)
            .allowsHitTesting(false)

            if p > 0.5 {
                CupertinoCompactHero(backTitle: AppState.title(of: state.albumBack), title: a.title,
                                     back: { state.screen = state.albumBack },
                                     play: a.owned || !a.acquisitionRestricted ? { state.actions.play(album: a) } : nil,
                                     picture: { CoverView(album: coverAlbum).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous)) },
                                     trailingInset: state.queueOpen ? CupertinoQueueInspector.width + CU.Space.xl : CU.Space.xl,
                                     leadingInset: CupertinoArtistLayout.heroLeadingInset - CU.Shell.sidebarReduction(compact: state.sidebarCompact))
            }
            VStack(alignment: .leading, spacing: 0) {
                BackButton(title: AppState.title(of: state.albumBack), onDark: true) { state.screen = state.albumBack }.padding(.bottom, 8)
                HStack(alignment: .top, spacing: 24) {
                    FlipCover(rgid: state.related.releaseGroupMBID, cornerRadius: 12, spineStrip: true, albumID: a.owned ? a.remoteID : nil) { CoverView(album: coverAlbum).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)) }
                        .frame(width: 170, height: 170)
                        .shadow(color: CU.shadowInk.opacity(0.35), radius: 10, y: 5)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(a.title).font(CU.title(34)).lineLimit(1).minimumScaleFactor(0.5)
                        Button { state.openArtist(named: a.artist) } label: { Text(a.artist).font(CU.Font.title2.weighted(.semibold)) }
                            .buttonStyle(.plain).padding(.top, 4).accessibilityLabel("Open artist \(a.artist)")
                        Text(a.line([a.genre, a.yearText, tracks.isEmpty ? "" : "\(tracks.count) tracks" + (state.library.isLive ? "" : ", 41 minutes")]))
                            .opacity(0.85).padding(.top, 4)
                        HStack(spacing: 8) {
                            if let q = tracks.first(where: \.owned)?.format, !q.isEmpty {
                                CUQualityBadge(text: q, surface: .onMedia)
                            }
                            CUQualityBadge(text: "\(owned) of \(tracks.count) owned", surface: .onMedia)
                            if let edition = state.related.editionIdentity, edition.isConfirmed {
                                if let orig = edition.fields.originalReleaseDate?.value, !orig.isEmpty, orig.prefix(4) != a.yearText.prefix(4) {
                                    CUQualityBadge(text: "Original \(orig.prefix(4))", surface: .onMedia)
                                } else {
                                    CUQualityBadge(text: "Verified edition", surface: .onMedia)
                                }
                            }
                        }
                        .padding(.top, 8).padding(.bottom, 16)
                        HStack(spacing: 8) {
                            if a.owned || !a.acquisitionRestricted {
                                Button { state.actions.play(album: a) } label: { Label("Play", systemImage: "play.fill") }
                                    .buttonStyle(CapsuleButtonStyle(primary: true))
                                Button { } label: { Label("Shuffle", systemImage: "shuffle") }
                                    .buttonStyle(CapsuleButtonStyle(translucent: true))
                            }
                            BookletOpener(title: a.title, rgid: state.related.releaseGroupMBID) { open in
                                Button(action: open) { Label("Booklet", systemImage: "book") }
                                    .buttonStyle(CapsuleButtonStyle(translucent: true))
                                    .help("The album's booklet pages from the Cover Art Archive")
                            }
                            if state.canShowAlbumPaths {
                                Button { state.showAlbumPaths() } label: { Label("Paths", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
                                    .buttonStyle(CapsuleButtonStyle(translucent: true))
                                    .help("Albums in your library linked to this one by credits, works, years and sound")
                            }
                            if !a.owned && !a.acquisitionRestricted {
                                Button { state.actions.get(album: a) } label: { Label(state.acquisition.buttonLabel(for: a) == "Get" ? "Get album" : state.acquisition.buttonLabel(for: a), systemImage: "plus") }
                                    .buttonStyle(CapsuleButtonStyle(translucent: true)).disabled(!state.acquisition.canGet(a))
                                    .help(state.acquisition.detail(for: a))
                            } else if missingCount > 0, let action = state.acquisition.missingSongsButton(for: a, missingTracks: tracks.filter { !$0.owned }) {
                                Button { state.getMissingSongs(of: a, tracks: tracks) } label: {
                                    Label(action.label, systemImage: "plus") }
                                    .buttonStyle(CapsuleButtonStyle(translucent: true)).disabled(!action.enabled)
                                    .help(action.detail)
                            }
                        }
                    }
                }
            }
            .foregroundStyle(CU.onMedia)
            .padding(.leading, CupertinoArtistLayout.heroLeadingInset - CU.Shell.sidebarReduction(compact: state.sidebarCompact))
            .padding(.top, CupertinoArtistLayout.heroTopInset)
            .padding(.trailing, state.queueOpen ? CupertinoQueueInspector.width + CU.Space.xl : CU.Space.xl)
            .opacity(p > 0.5 ? 0 : 1 - p * 2).allowsHitTesting(p <= 0.5)
        }
        .frame(height: CupertinoArtistLayout.height(progress: p), alignment: .top).clipped()
        .accessibilityElement(children: .contain)
    }
}

/// The space between the tab buttons and whatever the tab shows, the same for every tab.
enum AlbumTabGap { static let value: CGFloat = 28 }

enum AlbumTab: String, CaseIterable, Identifiable {
    case tracks = "Tracks", notes = "Details", booklet = "Booklet", credits = "Credits", reviews = "Reviews"
    var id: String { rawValue }
}

struct CupertinoAlbum: View {
    let state: AppState
    var heroOffset: Binding<CGFloat> = .constant(0)
    var heroScroll: HeroScrollState? = nil
    @State private var tab: AlbumTab = .tracks

    var body: some View {
        let a = state.selectedAlbum
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: CupertinoArtistLayout.span)   // the room the full hero takes above the compact one
                if state.related.albumArtists.count >= 2 {
                    albumArtistsRow(state.related.albumArtists).padding(.top, 16)
                }
                tabBar.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 16)
                switch tab {
                case .tracks: tracksTab(a)
                case .notes: CupertinoAlbumSpread(state: state, part: .notes).padding(.top, AlbumTabGap.value)
                case .booklet: AlbumBookletTab(state: state).padding(.top, AlbumTabGap.value)
                case .credits: CupertinoAlbumSpread(state: state, part: .credits).padding(.top, AlbumTabGap.value)
                case .reviews: CupertinoAlbumSpread(state: state, part: .reviews).padding(.top, AlbumTabGap.value)
                }
            }
            .padding(.horizontal, CU.Space.xl)
            .pageBottomClearance()
        }
        .scrollEdgeEffectStyle(.hard, for: .top)
        .reportsHeroOffset(heroOffset, scrollState: heroScroll)
        .task(id: "\(a.id)|\(a.remoteID ?? "")|\(a.artist)|\(a.title)") { await state.loadSelectedAlbum() }
        .onChange(of: "\(a.id)|\(a.remoteID ?? "")|\(a.artist)|\(a.title)") { _, _ in tab = .tracks }
        // A song opened from a Library search is marked and scrolled into view once the tracks arrive.
        .onChange(of: state.library.tracks) { _, tracks in
            if state.highlightedSong != nil, let t = tracks.first(where: { isHighlighted($0) }) { tab = .tracks; withAnimation { proxy.scrollTo(t.id, anchor: .center) } }
        }
        }
    }

    private func albumArtistsRow(_ artists: [SimilarArtistEntry]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Artists on this album")
                .font(CU.Font.caption.weighted(.semibold))
                .foregroundStyle(CU.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(artists) { entry in
                        Button { state.openArtist(named: entry.name) } label: {
                            HStack(spacing: 8) {
                                ZStack {
                                    Circle().fill(CU.accent.opacity(0.16))
                                    Text(String(entry.name.prefix(1)).uppercased())
                                        .font(CU.Font.caption.weighted(.semibold))
                                        .foregroundStyle(CU.accent)
                                }
                                .frame(width: 26, height: 26)
                                Text(entry.name)
                                    .font(CU.Font.body.weighted(.medium))
                                    .foregroundStyle(CU.text)
                                    .lineLimit(1)
                            }
                            .padding(.leading, 6).padding(.trailing, 12).padding(.vertical, 6)
                            .background(CU.bgFill, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(entry.name)
                    }
                }
            }
        }
    }

    private var tabBar: some View {
        HStack(spacing: 8) {
            ForEach(AlbumTab.allCases) { t in
                Button { tab = t } label: {
                    Text(t.rawValue).font(CU.Font.body.weighted(.semibold))
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(tab == t ? CU.accent : CU.bgFill, in: Capsule())
                        .foregroundStyle(tab == t ? CU.onAccent : CU.text)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.rawValue).accessibilityAddTraits(tab == t ? [.isButton, .isSelected] : .isButton)
            }
        }
    }

    @ViewBuilder private func tracksTab(_ a: AlbumItem) -> some View {
        // One column as wide as the track table: the table, "More by" and the related lists share its edges, and each row of
        // covers or photos starts at the same leading edge.
        VStack(alignment: .leading, spacing: 0) {
            trackTable.frame(maxWidth: .infinity, alignment: .leading)
            let more = state.library.more(by: a)
            if !more.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("More by \(a.artist)").font(CU.title(20)).padding(.top, 40).padding(.bottom, 16)
                        .accessibilityAddTraits(.isHeader)
                    HStack(alignment: .top, spacing: AlbumColumn.gap) {
                        ForEach(more) { m in
                            Button { state.open(album: m) } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    CoverView(album: m).frame(width: AlbumColumn.tile(5)).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .shadow(color: CU.shadowInk.opacity(0.2), radius: 7, y: 4)
                                    Text(m.title).fontWeight(.semibold).lineLimit(1)
                                }
                                .font(CU.Font.body.weighted(.regular)).frame(width: AlbumColumn.tile(5), alignment: .leading)
                            }
                            .buttonStyle(.plain).accessibilityLabel("Open \(m.title)")
                        }
                    }
                    .frame(width: AlbumColumn.width, alignment: .leading)
                }
            }
            AlbumRelatedGrids(state: state).padding(.top, 8)
        }
        .frame(maxWidth: AlbumColumn.width, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, AlbumTabGap.value)
    }

    private func isHighlighted(_ t: TrackItem) -> Bool {
        guard let h = state.highlightedSong else { return false }
        return LibrarySearch.fold(t.title) == LibrarySearch.fold(h)
    }

    private var trackTable: some View {
        let highlightedKey = state.highlightedSong.map(LibrarySearch.fold)
        return LazyVStack(spacing: 0) {
            headerRow
            ForEach(state.library.tracks.enumerated(), id: \.element.id) { i, t in
                let highlighted = highlightedKey != nil && LibrarySearch.fold(t.title) == highlightedKey
                AlbumTrackRow(state: state, track: t, index: i, shaded: i % 2 == 0, highlighted: highlighted)
                    .id(t.id)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var headerRow: some View {
        HStack(spacing: 0) {
            AlbumTrackCell(width: AlbumTrackColumns.widths[0]) { Text("#") }
            AlbumTrackCell(width: AlbumTrackColumns.widths[1]) { Text("Track") }
            AlbumTrackCell(width: AlbumTrackColumns.widths[2]) { Text("Duration").lineLimit(1).fixedSize() }
            AlbumTrackCell(width: AlbumTrackColumns.widths[3]) { Text("Quality") }
            AlbumTrackCell(width: AlbumTrackColumns.widths[4]) { EmptyView() }
        }
        .font(CU.Font.callout.weighted(.medium))
        .monospacedDigit()
        .foregroundStyle(CU.textSecondary)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            Rectangle().fill(CU.shadowInk.opacity(0.08)).frame(height: 1)
        }
        .accessibilityElement(children: .contain)
    }
}

private enum AlbumTrackColumns {
    static let widths: [CGFloat?] = [44, nil, 84, 110, 96]
}

/// A ZStack keeps the cell's width even when its content is empty (modifiers on an EmptyView vanish).
private struct AlbumTrackCell<Content: View>: View {
    let width: CGFloat?
    var trailing = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack(alignment: trailing ? .trailing : .leading) { Color.clear.frame(height: 1); content() }
            .padding(.horizontal, 8)
            .frame(width: width)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
    }
}

/// Isolated track row so playback state (`isCurrent` / `player.isPlaying`) only invalidates track rows instead of the whole album page.
func albumTrackSubtitle(albumArtist: String, trackArtist: String?, workLine: String?) -> String? {
    guard isVariousArtists(albumArtist), let artist = individualTrackArtist(trackArtist) else { return workLine }
    return [artist, workLine].compactMap { $0 }.joined(separator: " · ")
}

private struct AlbumTrackRow: View {
    let state: AppState
    let track: TrackItem
    let index: Int
    let shaded: Bool
    let highlighted: Bool

    var body: some View {
        let on = state.isCurrent(track)
        let ms = !track.owned
        HStack(spacing: 0) {
            AlbumTrackCell(width: AlbumTrackColumns.widths[0]) {
                if on { PlayingBars(active: state.player.isPlaying, color: CU.onAccent, pointSize: CU.Font.body.size) }
                else { Text("\(index + 1)").lineLimit(1).fixedSize() }
            }
            AlbumTrackCell(width: AlbumTrackColumns.widths[1]) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.title).lineLimit(1)
                    let workLine = AlbumEditionFormatter.trackSubtitle(for: track.songID, in: state.related.editionIdentity)
                    if let subtitle = albumTrackSubtitle(albumArtist: state.selectedAlbum.artist, trackArtist: track.artist, workLine: workLine) {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(on ? CU.onAccent.opacity(0.82) : CU.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
            AlbumTrackCell(width: AlbumTrackColumns.widths[2]) { Text(track.duration).lineLimit(1).fixedSize() }
            AlbumTrackCell(width: AlbumTrackColumns.widths[3]) {
                if track.owned {
                    CUQualityBadge(text: track.format, surface: on ? .playing : .standard)
                } else { Text("Not owned") }
            }
            AlbumTrackCell(width: AlbumTrackColumns.widths[4]) {
                if track.owned {
                    Menu {
                        trackMenuItems
                    } label: {
                        Text("···")
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("Actions for \(track.title)")
                } else if !state.selectedAlbum.acquisitionRestricted {
                    let label = state.acquisition.buttonLabel(for: state.selectedAlbum, song: track.title)
                    Button(label == "Get" ? "Get track" : label) {
                        state.actions.getSong(album: state.selectedAlbum, title: track.title, trackNumber: track.trackNumber ?? (index + 1))
                    }
                    .buttonStyle(CapsuleButtonStyle(small: true))
                    .disabled(!state.acquisition.canGet(state.selectedAlbum, song: track.title))
                    .help(state.acquisition.detail(for: state.selectedAlbum, song: track.title))
                }
            }
        }
        .font(CU.Font.body.weighted(.regular))
        .monospacedDigit()
        .foregroundStyle(ms ? CU.textSecondary : (on ? CU.onAccent : CU.text))
        .padding(.vertical, 4)
        .background {
            if on { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(CU.accent) }
            else if shaded && !ms { Rectangle().fill(CU.bgPanel) }
        }
        .overlay(alignment: .bottom) {
            if ms { Rectangle().stroke(CU.textTertiary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])).frame(height: 1.5) }
        }
        .overlay { if highlighted { RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(CU.accent, lineWidth: 2).allowsHitTesting(false) } }
        .background { if highlighted { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(CU.accent.opacity(0.14)) } }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { if track.owned { state.playAlbum(state.selectedAlbum, startAt: index, songID: track.songID) } }
        .contextMenu { if track.owned { trackMenuItems } }
        .help(track.owned ? "Double-click to play" : "")
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var trackMenuItems: some View {
        Button("Play") { state.playAlbum(state.selectedAlbum, startAt: index, songID: track.songID) }
        AddToPlaylistMenu(state: state, songID: track.songID)
        if let item = state.queueItem(for: track) {
            Button("Play Next") { state.player.playNext(item) }
            Button("Add to Queue") { state.player.addToQueue(item) }
            if state.radio.sonicAvailable {
                Button("Tracks That Sound Like This") { state.startSonicRadio(seed: item) }
                Button("Sonic Path from Playing Track") { state.showSonicPath(to: item) }
            }
        }
    }
}
