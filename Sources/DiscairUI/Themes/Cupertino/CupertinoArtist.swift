import DiscairLibrarian
import Observation
import SwiftUI

/// Artist: a banner (colour field from the artwork, until real blurred art arrives in M5) with the bold sans name,
/// Top Songs, Albums with the missing ones dashed and a Get button. Mockup: `R.cupertino.artist`.
/// The banner runs edge to edge under the sidebar and toolbar; only the lists below it scroll.
/// The artist page's single text column and its rhythm: the biography, the album grid and the similar artists share its edges.
enum ArtistSpacing {
    static let columnWidth: CGFloat = 640
    static let columns = 4
    static let gap: CGFloat = 16
    /// Above a section headline, then (a little less) between it and its row.
    static let beforeHeading: CGFloat = 44
    static let afterHeading: CGFloat = 32
}
enum CupertinoArtistLayout {
    static let bannerHeight: CGFloat = 356
    /// Shared Album and Artist hero geometry: the toolbar-relative back-button line and body-column edge.
    static let heroTopInset: CGFloat = 76
    static let heroLeadingInset: CGFloat = CU.Shell.contentLeading + CU.Space.xl
    static let actionGap: CGFloat = 14
    /// The hero's height once the page has scrolled (D1.4): back button, small picture, title and Play on one line.
    static let compactHeight: CGFloat = 96
    /// The scroll distance over which the hero shrinks from `bannerHeight` to `compactHeight`.
    static let span: CGFloat = bannerHeight - compactHeight
    /// Fade at the hero's bottom edge, so the sidebar gutter has no hard step (D1.2); shorter when compact.
    static let fade: CGFloat = 40

    /// Clamps scroll travel to the hero collapse range so scrolling past `span` stops emitting state updates.
    static func clampedOffset(contentOffsetY: CGFloat, topInset: CGFloat, span: CGFloat = span) -> CGFloat {
        min(max(0, contentOffsetY + topInset), span)
    }

    /// The hero follows the scroll offset directly (no timer, no repeating animation). With Reduce Motion it snaps between the two heights.
    static func progress(offset: CGFloat, reduceMotion: Bool, span: CGFloat = span) -> CGFloat {
        let p = min(max(offset / span, 0), 1)
        return reduceMotion ? (p > 0.5 ? 1 : 0) : p
    }
    static func height(progress p: CGFloat) -> CGFloat { bannerHeight - span * p }
}

/// Holds the collapsing hero scroll offset outside `CupertinoWindow`'s `@State` so only the banner re-evaluates while scrolling.
@MainActor
@Observable
final class HeroScrollState {
    var offset: CGFloat = 0
}

extension View {
    /// Fades the hero's colour field out over its last stretch, to whatever lies under it (`CU.content`).
    func heroBottomFade(progress p: CGFloat) -> some View {
        let f = CupertinoArtistLayout.fade - 24 * p
        return mask(alignment: .top) {
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: f)
            }
        }
    }
    /// Reports how far the scroll view has moved down from its resting position, clamped to the hero collapse range.
    func reportsHeroOffset(_ offset: Binding<CGFloat>, scrollState: HeroScrollState? = nil,
                           span: CGFloat = CupertinoArtistLayout.span) -> some View {
        onScrollGeometryChange(for: CGFloat.self) {
            CupertinoArtistLayout.clampedOffset(contentOffsetY: $0.contentOffset.y, topInset: $0.contentInsets.top, span: span)
        } action: { _, v in
            if let scrollState {
                if scrollState.offset != v { scrollState.offset = v }
            } else if offset.wrappedValue != v {
                offset.wrappedValue = v
            }
        }
    }
}

/// The compact hero: back button, small picture, title and Play on one line, left of the toolbar's controls.
struct CupertinoCompactHero<Picture: View>: View {
    let backTitle: String
    let title: String
    let back: () -> Void
    let play: (() -> Void)?
    @ViewBuilder let picture: Picture
    let trailingInset: CGFloat
    var leadingInset: CGFloat = CupertinoArtistLayout.heroLeadingInset

    var body: some View {
        HStack(spacing: 16) {
            BackButton(title: backTitle, onDark: true, action: back)
            picture.frame(width: 36, height: 36)
            Text(title).font(CU.title(20)).lineLimit(1)
            Spacer(minLength: 0)
            if let play {
                Button(action: play) { Label("Play", systemImage: "play.fill") }.buttonStyle(CapsuleButtonStyle(primary: true))
            }
        }
        .foregroundStyle(CU.onMedia)
        .padding(.leading, leadingInset).padding(.trailing, trailingInset).padding(.top, 54)
    }
}

struct CupertinoArtistBanner: View {
    let state: AppState
    /// Scroll offset of the page below; the banner shrinks with it.
    var offset: CGFloat = 0
    var heroScroll: HeroScrollState? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var collage = ArtistCollageModel()
    @State private var pickingPhoto = false
    @State private var showingIdentity = false
    @Environment(\.artwork) private var artwork

    /// Three dots beside the name: Connections, Timeline, Change photo, and Identity & Sources of this artist.
    private var artistMenu: some View {
        Menu {
            Button { open(.connections) } label: { Label("Connections", systemImage: "point.3.connected.trianglepath.dotted") }
            Button { open(.timeline) } label: { Label("Timeline", systemImage: "clock") }
            Divider()
            Button { pickingPhoto = true } label: { Label("Change photo…", systemImage: "photo") }
            if !state.selectedArtistIsUnowned {
                Button { showingIdentity = true } label: { Label("Identity & Sources…", systemImage: "person.text.rectangle") }
            }
        } label: {
            Image(systemName: "ellipsis").font(CU.Icon.row(.bold)).rotationEffect(.degrees(90))
                .frame(width: 28, height: 28)
                .background(Circle().fill(CU.onMedia.opacity(0.22)))
                .contentShape(Circle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("Connections, Timeline, photo, and identity for \(state.selectedArtist.name)")
        .accessibilityLabel("More about \(state.selectedArtist.name)")
        .sheet(isPresented: $pickingPhoto) {
            ArtistPhotoPickerSheet(artistName: state.selectedArtist.name)
        }
        .sheet(isPresented: $showingIdentity) {
            ArtistIdentitySheet(state: state)
        }
    }

    private func open(_ screen: Screen) {
        let artist = state.selectedArtist
        state.screen = screen
        Task { if screen == .connections { await state.loadConnections(for: artist) } else { await state.loadTimeline(for: artist) } }
    }
    var body: some View {
        let lib = state.library
        let request = ArtistCollageModel.Request(sources: state.related.ownedGroups, generation: artwork?.generation ?? 0)
        let h = (lib.isLive ? LibraryModel.hue(for: state.selectedArtist.name) : Fixtures.albums[1].hue) / 360
        let p = CupertinoArtistLayout.progress(offset: heroScroll?.offset ?? offset, reduceMotion: reduceMotion)
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
            CU.artwork(hue: h, saturation: 0.45, brightness: 0.45)
            RadialGradient(colors: [CU.artwork(hue: h, saturation: 0.6, brightness: 0.9).opacity(0.95), .clear],
                           center: UnitPoint(x: 0.2, y: 0.1), startRadius: 0, endRadius: 800)
            RadialGradient(colors: [CU.artwork(hue: (h + 0.1).truncatingRemainder(dividingBy: 1), saturation: 0.7, brightness: 0.6).opacity(0.9), .clear],
                           center: UnitPoint(x: 0.9, y: 0.9), startRadius: 0, endRadius: 700)
            // The blurred cover is always the backdrop; the artist's own photos (band and session pictures the artwork pipeline
            // identified) lie over it as a mosaic that fills the banner, so an artist with no other photo keeps the blur.
            if lib.isLive, let cover = lib.artistAlbums.first(where: \.hasArtwork) {
                BlurredArtwork(album: cover, px: 300, radius: 24); CU.shadowInk.opacity(0.12)
            }
            if lib.isLive, !collage.entries.isEmpty {
                CollageHeroBackdrop(entries: collage.entries).transition(.opacity)
                CU.shadowInk.opacity(0.38)
            }
            LinearGradient(colors: [CU.shadowInk.opacity(0.0), CU.shadowInk.opacity(0.4)], startPoint: .top, endPoint: .bottom)
            }
            .frame(height: CupertinoArtistLayout.bannerHeight)
            .frame(maxWidth: .infinity, alignment: .top)
            .frame(height: CupertinoArtistLayout.height(progress: p), alignment: .top)
            .clipped()
            .heroBottomFade(progress: p)
            .allowsHitTesting(false)

            if p > 0.5 {
                CupertinoCompactHero(backTitle: AppState.title(of: state.artistBack), title: state.selectedArtist.name,
                                     back: { state.closeArtist() },
                                     play: state.selectedArtistIsUnowned ? nil : { state.actions.play(album: lib.artistAlbums.first ?? Fixtures.albums[1]) },
                                     picture: { ArtistPhoto(name: state.selectedArtist.name, size: 36) },
                                     trailingInset: state.queueOpen ? CupertinoQueueInspector.width + 40 : 40,
                                     leadingInset: CupertinoArtistLayout.heroLeadingInset - CU.Shell.sidebarReduction(compact: state.sidebarCompact))
            }
            VStack(alignment: .leading, spacing: 0) {
                BackButton(title: AppState.title(of: state.artistBack), onDark: true) { state.closeArtist() }.padding(.bottom, 14)
                HStack(alignment: .center, spacing: 28) {
                    ArtistPhoto(name: state.selectedArtist.name, size: 210)
                        .overlay(Circle().stroke(CU.onMedia.opacity(0.85), lineWidth: 4))
                        .shadow(color: CU.shadowInk.opacity(0.35), radius: 14, y: 6)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .lastTextBaseline, spacing: 12) {
                            Text(state.selectedArtist.name).font(CU.Font.heroMetric.weighted(.bold)).tracking(-1.5).lineLimit(1).minimumScaleFactor(0.5)
                            artistMenu.offset(y: -6)
                        }
                        ArtistOwnershipLabel(state: state).opacity(0.85).padding(.top, 8).padding(.bottom, 16)
                        HStack(spacing: CupertinoArtistLayout.actionGap) {
                            if !state.selectedArtistIsUnowned {
                            Button { state.actions.play(album: lib.artistAlbums.first ?? Fixtures.albums[1]) } label: { Label("Play", systemImage: "play.fill") }
                                .buttonStyle(CapsuleButtonStyle(primary: true))
                            }
                            Button { } label: { Label("Shuffle", systemImage: "shuffle") }
                                .buttonStyle(CapsuleButtonStyle(translucent: true))
                            if let mbid = state.selectedArtist.musicBrainzID, UUID(uuidString: mbid) != nil {
                                Menu {
                                    Button("Start Artist Radio") { state.radioMix.open(.init(kind: .artist, artistMBID: mbid)) }
                                    Button("Discovery Mix") { state.radioMix.open(.init(kind: .discovery, artistMBID: mbid)) }
                                } label: {
                                    Label("Artist Radio", systemImage: "music.note.list")
                                        .capsulePill(
                                            foreground: state.radioMix.isConnected ? CU.onMedia : CU.textTertiary,
                                            fill: CU.shadowInk.opacity(0.38),
                                            stroke: CU.onMedia.opacity(0.7)
                                        )
                                }
                                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                                .disabled(!state.radioMix.isConnected)
                            }
                            if state.canShowArtistPaths {
                                Button { state.showArtistPaths() } label: { Label("Paths", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
                                    .buttonStyle(CapsuleButtonStyle(translucent: true))
                                    .help("Tracks, albums and artists linked to this artist by credits, labels, compositions and scene")
                            }
                        }
                    }
                    .frame(maxWidth: 620, alignment: .leading)
                    .padding(.horizontal, 24).padding(.vertical, 20)
                    // Keep the contrast aid local to the text group. Overscan and blur the elliptical
                    // falloff so it dissolves into the collage without exposing a panel-shaped boundary.
                    .background {
                        EllipticalGradient(
                            stops: [
                                .init(color: CU.shadowInk.opacity(0.55), location: 0),
                                .init(color: CU.shadowInk.opacity(0.42), location: 0.38),
                                .init(color: CU.shadowInk.opacity(0.18), location: 0.76),
                                .init(color: .clear, location: 1)
                            ],
                            center: UnitPoint(x: 0.24, y: 0.5),
                            startRadiusFraction: 0.04,
                            endRadiusFraction: 1
                        )
                        // Overscan before blurring so the feather extends beyond the gradient's
                        // original bounds instead of revealing its rectangular layout edge.
                        .padding(-40)
                        .blur(radius: 34)
                    }
                }
            }
            .foregroundStyle(CU.onMedia)
            .padding(.leading, CupertinoArtistLayout.heroLeadingInset - CU.Shell.sidebarReduction(compact: state.sidebarCompact))
            .padding(.top, CupertinoArtistLayout.heroTopInset)
            .padding(.trailing, state.queueOpen ? CupertinoQueueInspector.width + 40 : 40)
            .opacity(p > 0.5 ? 0 : 1 - p * 2).allowsHitTesting(p <= 0.5)
        }
        .frame(height: CupertinoArtistLayout.height(progress: p), alignment: .top).clipped()
        // Clipping only limits drawing; the hero must not receive presses in the albums below it.
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .task(id: request) {
            await collage.load(request, store: artwork)
        }
    }
}

private struct ArtistOwnershipLabel: View {
    let state: AppState

    var body: some View {
        if state.selectedArtistIsUnowned {
            Text("Not in your library")
        } else if state.library.isLive {
            let albums = state.shownArtistAlbums
            Text("\(albums.count(where: \.owned)) of \(albums.count) albums owned")
        } else {
            Text("3 of 5 albums owned · Post-rock, Synth-pop")
        }
    }
}

struct CupertinoArtist: View {
    let state: AppState
    var heroOffset: Binding<CGFloat> = .constant(0)
    var heroScroll: HeroScrollState? = nil
    private let top: [(title: String, album: Int, sub: String, missing: Bool)] = [
        ("Life's What You Make It", 11, "The Colour of Spring", true), ("Such a Shame", 13, "Album", false),
        ("Myrrhman", 0, "Album", false), ("Talk Talk", 12, "Album", false),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: CupertinoArtistLayout.span)   // the room the full hero takes above the compact one
                if !state.library.isLive {   // top songs need a Navidrome call the client does not have yet
                    Text("Top tracks").font(CU.title(20)).padding(.top, 24).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 24), GridItem(.flexible())], spacing: 0) {
                        ForEach(Array(top.enumerated()), id: \.offset) { _, t in songRow(t) }
                    }
                }
                // The bio and the albums on the left; the numbered top songs on the right (the page is the web's, in this theme).
                HStack(alignment: .top, spacing: 32) {
                    // One left-aligned column: the bio, the album grid and the similar artists share the portrait's leading edge.
                    VStack(alignment: .leading, spacing: 0) {
                        if state.library.isLive {
                            ArtistBio(state: state)
                            ArtistAlternateSpellingsRow(primaryName: state.selectedArtist.name, identity: state.related.artistIdentity)
                        }
                        if state.library.isLive, state.related.loading || state.related.incomplete { relatedStatus }
                        Text("Albums").font(CU.title(20)).padding(.top, ArtistSpacing.beforeHeading).padding(.bottom, ArtistSpacing.afterHeading).accessibilityAddTraits(.isHeader)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: ArtistSpacing.gap, alignment: .top), count: ArtistSpacing.columns),
                                  alignment: .leading, spacing: ArtistSpacing.gap) {
                            ForEach(state.shownArtistAlbums) { a in albumTile(a) }
                        }
                        if state.library.isLive {
                            ArtistSimilarRow(state: state)
                            ArtistContextLinksSection(links: state.related.artistIdentity?.contextLinks ?? [])
                        }
                    }
                    .frame(maxWidth: ArtistSpacing.columnWidth, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if state.library.isLive { TopSongsPanel(state: state).padding(.top, 16) }
                }
            }
            .padding(.horizontal, CU.Space.xl)
            .pageBottomClearance()
        }
        .scrollEdgeEffectStyle(.hard, for: .top)
        .reportsHeroOffset(heroOffset, scrollState: heroScroll)
        .task(id: state.selectedArtist.id) { await state.loadSelectedArtist() }
    }

    @ViewBuilder private var relatedStatus: some View {
        Text(state.related.loading ? "Still looking for the biography and top tracks…" : (state.related.lastError ?? "The Librarian had not finished.") + " Reopen the page to ask again.")
            .font(CU.Font.callout.weighted(.regular)).foregroundStyle(CU.textSecondary).padding(.top, 8)
    }

    private func songRow(_ t: (title: String, album: Int, sub: String, missing: Bool)) -> some View {
        HStack(spacing: 8) {
            CoverView(album: Fixtures.albums[t.album]).frame(width: 40).clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            VStack(alignment: .leading, spacing: 0) {
                Text(t.title).fontWeight(.semibold).lineLimit(1)
                Text(t.sub).font(CU.Font.callout.weighted(.regular)).foregroundStyle(CU.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if t.missing {
                Button("Get") { state.actions.get(album: Fixtures.albums[t.album]) }.buttonStyle(CapsuleButtonStyle(small: true))
            } else {
                Text("4:49").font(CU.Font.callout.weighted(.regular)).monospacedDigit().foregroundStyle(CU.textSecondary)
            }
        }
        .font(CU.Font.body.weighted(.regular)).padding(.horizontal, 8).padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    func albumTile(_ a: AlbumItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { state.open(album: a) } label: {
                VStack(alignment: .leading, spacing: 0) {
                    CoverView(album: a).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .opacity(a.owned ? 1 : 0.35)
                        .overlay {
                            if !a.owned {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(CU.textTertiary, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                                    .padding(-4)
                                    .allowsHitTesting(false)
                            }
                        }
                        .shadow(color: CU.shadowInk.opacity(a.owned ? 0.2 : 0), radius: 7, y: 4)
                        .padding(.bottom, 8)
                        .contentShape(Rectangle())
                    Text(a.title).fontWeight(.semibold).lineLimit(1)
                    Text(a.line([a.essential ? "Essentials" : "", a.yearText, a.owned ? "" : "Missing"])).foregroundStyle(CU.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(a.owned ? "Open \(a.title)" : "\(a.title), missing")
            if !a.owned {
                Button(state.acquisition.buttonLabel(for: a)) { state.actions.get(album: a) }
                .buttonStyle(CapsuleButtonStyle(small: true))
                .contentShape(Capsule())
                .padding(.top, 8)
                .disabled(!state.acquisition.canGet(a))
                .help(state.acquisition.detail(for: a))
            }
        }
        .font(CU.Font.body.weighted(.regular)).frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}
