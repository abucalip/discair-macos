import DiscairLibrarian
import SwiftUI

/// Cupertino (macOS, Day or Night). Spec: `docs/design/macos-m4/mockups.html`, `R.cupertino`.
/// Rules: glass only on controls (sidebar, toolbar pieces, centre display); opaque white content;
/// bold SF Pro Display titles (not serif); red-pink accent; Up Next as a trailing inspector.
struct CupertinoTheme: DiscairTheme {
    let id = ThemeID.cupertino
    let name = "Cupertino"
    var colorScheme: ColorScheme { CUPalette.current.isNight ? .dark : .light }

    func window(state: AppState) -> AnyView {
        AnyView(CupertinoWindow(state: state))
    }
}

/// An sRGB colour kept as hex, so the contrast of every token can be measured in tests.
struct CURGB: Equatable, Sendable {
    let hex: UInt32
    init(_ hex: UInt32) { self.hex = hex }

    private func channel(_ shift: UInt32) -> Double { Double((hex >> shift) & 0xFF) / 255 }
    var color: Color { Color(red: channel(16), green: channel(8), blue: channel(0)) }

    /// WCAG 2 relative luminance.
    var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(channel(16)) + 0.7152 * linear(channel(8)) + 0.0722 * linear(channel(0))
    }

    /// WCAG 2 contrast ratio against another colour, 1 to 21.
    func contrast(with other: CURGB) -> Double {
        let (hi, lo) = luminance >= other.luminance ? (luminance, other.luminance) : (other.luminance, luminance)
        return (hi + 0.05) / (lo + 0.05)
    }
}

/// Cupertino (macOS) tokens. Values are section 4.1 of `docs/plans/redesign.md`; the stylesheet named there is the tie-breaker.
/// The old names (`accent`, `muted`, `ink`, `card`, `fill`) are kept as aliases of the new roles, so views that use them compile unchanged.
enum CU {
    // MARK: Colour roles
    // Read from `CUPalette.current` (Day or Night, set in Settings > Appearance), so no view holds a colour literal.

    private static var p: CUPalette { CUPalette.current }
    static var contentRGB: CURGB { p.content }                  // content ground
    static var bgPanelRGB: CURGB { p.panel }                    // grouped panels, inspector
    static var bgFillRGB: CURGB { p.fill }                      // neutral buttons and tracks on the content ground
    static var bgFillOnPanelRGB: CURGB { p.fillOnPanel }        // neutral buttons and tracks on a panel
    static var textRGB: CURGB { p.text }
    static var textSecondaryRGB: CURGB { p.textSecondary }
    static var textTertiaryRGB: CURGB { p.textTertiary }        // disabled and decorative only, never essential text
    static var separatorRGB: CURGB { p.separator }
    static var separatorStrongRGB: CURGB { p.separatorStrong }  // field and outline-button borders
    static var accentRGB: CURGB { p.accent }                    // main action, selection, highlighted series
    static var accentStrongRGB: CURGB { p.accentStrong }        // pressed; accent text on the tint
    static var accentTintRGB: CURGB { p.accentTint }            // selected row ground
    static var successRGB: CURGB { p.success }
    static var successTintRGB: CURGB { p.successTint }
    static var warningRGB: CURGB { p.warning }
    static var warningTintRGB: CURGB { p.warningTint }
    static var dangerRGB: CURGB { p.danger }                    // a brick hue, never the accent; always with an icon and a sentence
    static var dangerTintRGB: CURGB { p.dangerTint }
    static var infoRGB: CURGB { p.info }                        // not loaded, paused
    static var infoTintRGB: CURGB { p.infoTint }
    static var chart2RGB: CURGB { p.chart2 }                    // comparison line, baseline dot (graphic, 3:1)
    static var chart3RGB: CURGB { p.chart3 }                    // context bars
    static var chartGridRGB: CURGB { p.chartGrid }
    static var chartBaseRGB: CURGB { p.chartBase }
    static var trackerTrackRGB: CURGB { p.tracker }             // unfilled stage-tracker segments
    static var heatRGB: [CURGB] { p.heat }
    /// True for Night. Controls that need a different edge or weight by mode read this instead of the colour scheme.
    static var isNight: Bool { p.isNight }

    static var content: Color { contentRGB.color }
    static var bgPanel: Color { bgPanelRGB.color }
    static var bgFill: Color { bgFillRGB.color }
    static var bgFillOnPanel: Color { bgFillOnPanelRGB.color }
    static var text: Color { textRGB.color }
    static var textSecondary: Color { textSecondaryRGB.color }
    static var textTertiary: Color { textTertiaryRGB.color }
    static var separator: Color { separatorRGB.color }
    static var separatorStrong: Color { separatorStrongRGB.color }
    static var accent: Color { accentRGB.color }
    static var accentStrong: Color { accentStrongRGB.color }
    static var accentTint: Color { accentTintRGB.color }
    static var success: Color { successRGB.color }
    static var successTint: Color { successTintRGB.color }
    static var warning: Color { warningRGB.color }
    static var warningTint: Color { warningTintRGB.color }
    static var danger: Color { dangerRGB.color }
    static var dangerTint: Color { dangerTintRGB.color }
    static var info: Color { infoRGB.color }
    static var infoTint: Color { infoTintRGB.color }
    static var chart1: Color { accent }
    static var chart2: Color { chart2RGB.color }
    static var chart3: Color { chart3RGB.color }
    static var chartGhost: Color { bgFill }
    static var chartGrid: Color { chartGridRGB.color }
    static var chartBase: Color { chartBaseRGB.color }
    static var trackerTrack: Color { trackerTrackRGB.color }
    static var heat: [Color] { heatRGB.map(\.color) }
    /// The wash behind the window (pastel by day, near black at night); the glass sidebar and toolbar float over it.
    static var backdropRGB: [CURGB] { p.backdrop }
    static var backdrop: LinearGradient { LinearGradient(colors: backdropRGB.map(\.color), startPoint: .topLeading, endPoint: .bottomTrailing) }
    /// Glass tint: rgba(246,246,249,.74) by day in the mockup.
    static var glassTintRGB: CURGB { p.glassTint }

    // Roles added in M10b so that no view needs a colour literal.
    /// Label on the accent fill (the one primary action, a selected row): white by day, near black at night.
    static var onAccentRGB: CURGB { p.onAccent }
    static var onAccent: Color { onAccentRGB.color }
    /// White marks and text over artwork or a dark gradient. Not a light-ground colour.
    static let onMedia = Color.white
    /// Source of shadows and dimming scrims; always used with an opacity.
    static let shadowInk = Color.black
    /// Ground of the full-screen Now Playing page, behind the artwork-derived washes.
    static let playerGround = CURGB(0x3A2A1C).color
    /// A colour derived from album artwork (hue, saturation, brightness). The one place a hue is built.
    static func artwork(hue: Double, saturation: Double, brightness: Double) -> Color {
        Color(hue: hue, saturation: saturation, brightness: brightness)
    }

    /// SF Symbols sizes: 16 in rows, 12 in small buttons (section 4.3).
    enum Icon {
        static func row(_ weight: SwiftUI.Font.Weight = .regular) -> SwiftUI.Font { .system(size: 16, weight: weight) }
        static func small(_ weight: SwiftUI.Font.Weight = .regular) -> SwiftUI.Font { .system(size: 12, weight: weight) }
        /// Transport controls in the player (previous, next).
        static func transport(_ weight: SwiftUI.Font.Weight = .regular) -> SwiftUI.Font { .system(size: 24, weight: weight) }
        /// The large play and pause symbol.
        static func hero(_ weight: SwiftUI.Font.Weight = .regular) -> SwiftUI.Font { .system(size: 34, weight: weight) }
        /// The service status symbol in an empty or summary state.
        static func status(_ weight: SwiftUI.Font.Weight = .regular) -> SwiftUI.Font { .system(size: 32, weight: weight) }
    }

    /// Mockup glass: rgba(246,246,249,.74) over the blur. Bare `.regular` is too clear over the pastel backdrop.
    /// Offscreen screenshot renders blank when the tint is applied, so tests switch it off (`RenderMode`).
    static var glass: Glass {
        RenderMode.offscreenScreenshot ? .regular : .regular.tint(glassTintRGB.color.opacity(p.glassOpacity))
    }
    static let sidebarRadius: CGFloat = 20
    /// Shell geometry kept as it is (section 4.3). These are the named exceptions to the 4, 8, 16, 24, 32 scale: changing them
    /// would move every screen and the shared chrome.
    enum Shell {
        static let sidebarWidth: CGFloat = 216
        static let compactSidebarWidth: CGFloat = 88
        static func columnWidth(compact: Bool) -> CGFloat { compact ? compactSidebarWidth : sidebarWidth }
        static func sidebarReduction(compact: Bool) -> CGFloat { sidebarWidth - columnWidth(compact: compact) }
        /// Gap between the window edge and the floating sidebar; the artwork slot uses the same column.
        static let inset: CGFloat = 10
        static let contentLeading = sidebarWidth + 2 * inset
        static let contentTop: CGFloat = 66
        static let toolbarLeading: CGFloat = 238
        static let toolbarTop: CGFloat = 12
        /// Leading and top insets of `TrafficLights` inside `CupertinoSidebar` (10 outer + 10 inner + 8 spacing = 28 pt),
        /// shared with Now Playing so window buttons do not jump between screens (D6.1).
        static let trafficLightsLeading: CGFloat = inset * 2 + CU.Space.s
        static let trafficLightsTop: CGFloat = inset * 2 + CU.Space.s
        /// Vertical centre line of the traffic lights (28 + 12 / 2 = 34 pt, matching `CupertinoToolbar.centreY`).
        static let trafficLightsCentreY: CGFloat = trafficLightsTop + TrafficLights.defaultSize / 2
        /// 20 (sidebar) minus 8 (row padding), section 4.3.
        static let rowRadius: CGFloat = 12
        /// Room under the last row of every page: the player bar sits below the content, so this is the page's own bottom
        /// space (D3.2). The shell adds it once for every content scroll view.
        static let contentBottomInset: CGFloat = CU.Space.xl
    }
    static func title(_ size: CGFloat) -> SwiftUI.Font { .system(size: size, weight: .bold).width(.standard) }

    /// Every text and accent pair that must reach 4.5:1, for the palette now in use. `text.tertiary` is left out on purpose: decorative only.
    static var contrastPairs: [(name: String, text: CURGB, ground: CURGB)] { p.contrastPairs }

    // MARK: Spacing (4, 8, 16, 24, 32 only)

    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 16
        static let l: CGFloat = 24
        static let xl: CGFloat = 32
        static let scale: [CGFloat] = [xs, s, m, l, xl]
    }

    // MARK: Type roles (section 4.2)

    enum Font {
        struct Role: Equatable, Sendable {
            let size: CGFloat
            let lineHeight: CGFloat
            let weight: SwiftUI.Font.Weight
            /// Tracking in points. The eyebrow's +0.06em is stored as points at 11 pt.
            let tracking: CGFloat
            /// Set in capitals by the view; the role only records that the style is an eyebrow.
            let isCapitals: Bool

            var font: SwiftUI.Font { .system(size: size, weight: weight) }
            /// The same size with another weight, for the Semibold or Medium labels the mockups use at a role's size.
            func weighted(_ weight: SwiftUI.Font.Weight) -> SwiftUI.Font { .system(size: size, weight: weight) }
        }

        static let largeTitle = Role(size: 34, lineHeight: 40, weight: .bold, tracking: -0.4, isCapitals: false)
        static let heroMetric = Role(size: 44, lineHeight: 48, weight: .bold, tracking: -0.8, isCapitals: false)
        static let title1 = Role(size: 24, lineHeight: 32, weight: .bold, tracking: -0.3, isCapitals: false)
        static let title2 = Role(size: 20, lineHeight: 24, weight: .bold, tracking: -0.2, isCapitals: false)
        static let metric = Role(size: 24, lineHeight: 32, weight: .semibold, tracking: -0.3, isCapitals: false)
        static let title3 = Role(size: 17, lineHeight: 24, weight: .semibold, tracking: -0.1, isCapitals: false)
        static let headline = Role(size: 13, lineHeight: 20, weight: .semibold, tracking: 0, isCapitals: false)
        static let body = Role(size: 13, lineHeight: 20, weight: .regular, tracking: 0, isCapitals: false)
        static let callout = Role(size: 12, lineHeight: 18, weight: .regular, tracking: 0, isCapitals: false)
        static let caption = Role(size: 11, lineHeight: 16, weight: .regular, tracking: 0, isCapitals: false)
        static let eyebrow = Role(size: 11, lineHeight: 16, weight: .bold, tracking: 0.66, isCapitals: true)
    }
}

extension Text {
    /// Applies a `CU.Font.Role`'s size, weight and tracking. SwiftUI cannot set an exact line height on one `Text`;
    /// a block that needs one uses `lineSpacing(role.lineHeight - role.size)` where the view applies it.
    func cuRole(_ role: CU.Font.Role) -> Text { font(role.font).tracking(role.tracking) }
}

/// Adds bottom room inside a page's `ScrollView` content for the player bar (D3.2) and Pipeline card (D3.1).
/// Applied as content padding rather than `safeAreaInset` or `contentMargins` because macOS SwiftUI's `HostingScrollView`
/// clips click hit-testing to the bottom inset region, making rows near the player bar unclickable.
private struct PageBottomClearanceModifier: ViewModifier {
    @Environment(\.pipelineDockClearance) private var pipelineDockClearance
    func body(content: Content) -> some View {
        content.padding(.bottom, max(CU.Shell.contentBottomInset, pipelineDockClearance))
    }
}

extension View {
    func pageBottomClearance() -> some View {
        modifier(PageBottomClearanceModifier())
    }
}

struct CupertinoWindow: View {
    let state: AppState
    /// How far the Album or Artist page has scrolled; isolated in an observable holder so scrolling only updates the banner (D1.4).
    @State private var heroScroll = HeroScrollState()

    var body: some View {
        if state.screen == .nowPlaying {
            CupertinoNowPlaying(state: state)
        } else {
            library
        }
    }

    private var library: some View {
        let panelWidth = Self.trailingPanelWidth(for: state)
        let sidebarReduction = CU.Shell.sidebarReduction(compact: state.sidebarCompact)
        let artwork = CupertinoArtworkSlot(state: state)
        let hasHero = [.artist, .album, .genre].contains(state.screen)
        return VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                // Opaque content; flows under the floating sidebar and toolbar (content is never glass).
                content
                    .padding(.trailing, hasHero ? 0 : panelWidth)
                    .padding(.leading, CU.Shell.contentLeading - sidebarReduction)
                    .padding(.top, hasHero ? CupertinoArtistLayout.compactHeight : CU.Shell.contentTop)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(CU.content)

                if state.screen == .artist { CupertinoArtistBanner(state: state, heroScroll: heroScroll) }
                if state.screen == .album { CupertinoAlbumBanner(state: state, heroScroll: heroScroll) }   // under the sidebar and toolbar

                if state.screen == .genre, let genre = state.selectedGenre, let model = state.genreModel {
                    CupertinoGenreBanner(state: state, genre: genre, model: model, heroScroll: heroScroll)
                }

                CupertinoSidebar(state: state)
                    .padding(.bottom, artwork.sidebarClearance)
                CupertinoToolbar(state: state)
                    .padding(.leading, CU.Shell.toolbarLeading - sidebarReduction).padding(.trailing, panelWidth > 0 ? panelWidth + CU.Space.m : CU.Space.m).padding(.top, CU.Shell.toolbarTop)
                trailingInspector
            }
            .overlay(alignment: .bottom) { CupertinoNotice(state: state).padding(.bottom, CU.Space.l) }
            // The player runs along the bottom of the window (owner decision; Apple's guidance puts it at the top).
            CupertinoPlayerBar(state: state)
        }
        // Left of the player, under the sidebar: the playing cover as a large square, or the connection when nothing plays.
        .overlay(alignment: .bottomLeading) { artwork }
        .background(CU.backdrop)
        .foregroundStyle(CU.text)
        .onChange(of: state.screen) { _, _ in heroScroll.offset = 0 }
        .background(WindowConfigurator(canDragAt: { [state] point, size in
            Self.canDragWindow(at: point, size: size, state: state)
        }))
    }

    static func canDragWindow(at point: CGPoint, size: CGSize, state: AppState) -> Bool {
        let abovePlayer = point.y < size.height - CupertinoPlayerBar.height
        let panelWidth = trailingPanelWidth(for: state)
        if panelWidth > 0 && point.x > size.width - panelWidth && abovePlayer {
            return false
        }

        // Let Settings controls handle drags while keeping the surrounding window chrome draggable.
        if state.screen == .settings || state.screen == .equalizer {
            let contentLeading = CU.Shell.contentLeading - CU.Shell.sidebarReduction(compact: state.sidebarCompact)
            if point.x >= contentLeading && point.y >= CU.Shell.contentTop && abovePlayer {
                return false
            }
        }

        return true
    }

    /// Width of the active full-height trailing inspector (Queue, or Timeline/Atlas inspector when Queue is closed).
    static func trailingPanelWidth(for state: AppState) -> CGFloat {
        if state.queueOpen { return CupertinoQueueInspector.width }
        switch state.screen {
        case .timeline: return TimelineView.inspectorWidth
        case .atlas: return AtlasView.inspectorWidth
        default: return 0
        }
    }

    @ViewBuilder private var trailingInspector: some View {
        if state.queueOpen {
            CupertinoQueueInspector(state: state).frame(maxWidth: .infinity, alignment: .trailing)
        } else if state.screen == .timeline {
            TimelineInspector(state: state, style: .cupertino).frame(maxWidth: .infinity, alignment: .trailing)
        } else if state.screen == .atlas {
            AtlasInspector(state: state, style: .cupertino).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    @ViewBuilder private var content: some View {
        switch state.screen {
        case .home: CupertinoHome(state: state)
        case .album: CupertinoAlbum(state: state, heroScroll: heroScroll)
        case .queue, .albums, .library, .artists, .recent: CupertinoLibraryHub(state: state)
        case .artist: CupertinoArtist(state: state, heroScroll: heroScroll)
        case .genre:
            if let genre = state.selectedGenre, let model = state.genreModel {
                CupertinoGenre(state: state, genre: genre, model: model, heroScroll: heroScroll)
                    .id(genre.tag)
            }
        case .settings: CupertinoSettings(state: state)
        case .downloads: CupertinoDownloads(state: state)
        case .mixes: CupertinoMixes(state: state)
        case .discover: CupertinoDiscover(state: state)
        case .equalizer: CupertinoEQ(state: state)
        case .gapRadar: CupertinoGapRadar(state: state)
        case .connections: GraphExplorerView(state: state, style: .cupertino)
        case .atlas: AtlasView(state: state, style: .cupertino, showsInspector: false)
        case .timeline: TimelineView(state: state, style: .cupertino, showsInspector: false)
        case .smartPlaylists: CupertinoSmartPlaylists(state: state)
        case .radioGems: CupertinoRadioGems(state: state)
        case .history: CupertinoHistory(state: state)
        case .insights: CupertinoInsights(state: state)
        case .stations: CupertinoStations(state: state)
        // `body` shows Now Playing on its own, so it never reaches here; the case is listed so a new Screen must be placed.
        case .nowPlaying: CupertinoNowPlaying(state: state)
        }
    }
}

/// Owned music first (Home, Library), then the Discover group, then the tools. Playlists stay below.
struct CupertinoSidebar: View {
    let state: AppState
    private var compact: Bool { state.sidebarCompact }
    private var toggleTitle: String { compact ? "Expand sidebar" : "Compact sidebar" }
    private var selected: String {
        switch state.screen {
        case .home: "Home"
        case .queue, .library, .albums, .artists, .recent, .artist, .album, .genre: "Library"
        case .settings, .equalizer: "Settings"
        case .downloads: "Downloads"
        case .discover: "New"
        case .mixes: "Mixes"
        case .gapRadar: "Gap Radar"
        case .connections: "Connections"
        case .atlas: "Atlas"
        case .timeline: "Timeline"
        case .smartPlaylists: "Smart Playlists"
        case .radioGems: PlaylistsModel.radioGemsName
        case .history: "Library"
        case .insights: "Insights"
        case .stations: "Radio"
        default: "Home"
        }
    }
    private let discover: [(String, String, Screen)] = [
        ("sparkles", "New", .discover), ("square.3.layers.3d", "Mixes", .mixes), ("dot.radiowaves.left.and.right", "Gap Radar", .gapRadar),
        ("point.3.connected.trianglepath.dotted", "Connections", .connections), ("calendar.day.timeline.left", "Timeline", .timeline),
        ("map", "Atlas", .atlas), ("lightbulb", "Insights", .insights),
    ]

    /// Equal top gap before each sidebar group (Discover, tools, Playlists; D4.6).
    static let groupGap: CGFloat = CU.Space.m
    /// Shared sidebar group-header font (D4.6): the small bold grey label used by both Discover and Playlists.
    static let groupHeaderFont: SwiftUI.Font = CU.Font.eyebrow.font
    /// Leading indent of the icon and label for Discover sub-items (D4.7); the row highlight keeps the top-level leading edge.
    static let subItemIndent: CGFloat = CU.Space.m

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            TrafficLights()
                .padding(.leading, compact ? 0 : CU.Space.s)
                .frame(maxWidth: .infinity, alignment: compact ? .center : .leading)
                .overlay(alignment: .trailing) { if !compact { compactToggle } }
                .padding(.bottom, compact ? CU.Space.xs : CU.Space.m)
            if compact { compactToggle.frame(maxWidth: .infinity) }
            ScrollView {
                VStack(alignment: .leading, spacing: CU.Space.xs) {
                    row("house", "Home", .home)
                    row("books.vertical", "Library", .library)
                    row("radio", "Radio", .stations)
                    Button { state.discoverOpen.toggle() } label: {
                        HStack(spacing: CU.Space.s) {
                            Image(systemName: state.discoverOpen ? "chevron.down" : "chevron.right").font(CU.Icon.small(.bold)).frame(width: 18)
                            if !compact {
                                Text("Discover").font(Self.groupHeaderFont)
                                Spacer()
                            }
                        }
                        .foregroundStyle(CU.textSecondary).padding(.horizontal, CU.Space.s).padding(.vertical, CU.Space.xs)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, Self.groupGap)
                    .accessibilityLabel("Discover").accessibilityValue(state.discoverOpen ? "expanded" : "collapsed")
                    .accessibilityHint("Shows or hides the discovery pages")
                    .help("Discover")
                    if state.discoverOpen {
                        ForEach(discover, id: \.1) { icon, label, screen in row(icon, label, screen, indent: Self.subItemIndent) }
                    }
                    row("wand.and.stars", "Smart Playlists", .smartPlaylists)
                        .padding(.top, Self.groupGap)
                    row("arrow.down.circle", "Downloads", .downloads)
                    row("gearshape", "Settings", .settings)
                    if !compact {
                        Text("Playlists").font(Self.groupHeaderFont).foregroundStyle(CU.textSecondary)
                            .padding(.horizontal, CU.Space.s).padding(.vertical, CU.Space.xs)
                            .padding(.top, Self.groupGap)
                    }
                    if state.playlists.connected {
                        row("music.note.list", PlaylistsModel.radioGemsName, .radioGems)
                    }
                    ForEach(state.smart.lists) { list in
                        Button { state.smart.selectedID = list.id; state.screen = .smartPlaylists } label: {
                            HStack(spacing: CU.Space.s) {
                                Image(systemName: "music.note.list").foregroundStyle(CU.textSecondary).frame(width: 18)
                                if !compact { Text(list.name).lineLimit(1) }
                            }
                            .font(CU.Font.body.weighted(.regular)).foregroundStyle(CU.text)
                            .padding(.horizontal, CU.Space.s).frame(height: 32, alignment: .leading)
                            .frame(maxWidth: compact ? .infinity : nil)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(list.name)
                        .help(list.name)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(CU.Shell.inset).padding(.top, CU.Space.s)
        .frame(width: CU.Shell.columnWidth(compact: compact))
        .glassEffect(CU.glass, in: RoundedRectangle(cornerRadius: CU.sidebarRadius, style: .continuous))
        .padding(CU.Shell.inset)
    }

    private var compactToggle: some View {
        Button { state.sidebarCompact.toggle() } label: {
            Image(systemName: compact ? "chevron.right" : "chevron.left")
                .font(CU.Icon.small(.semibold))
                .foregroundStyle(CU.textSecondary)
                .frame(width: 28, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(toggleTitle)
        .help(toggleTitle)
    }

    private func row(_ icon: String, _ label: String, _ screen: Screen, indent: CGFloat = 0) -> some View {
        let on = label == selected
        // Mockup: 32 high, radius 12, 8 horizontal padding. Icons are secondary text; only the selected row takes the accent,
        // as an accent-tint ground, accent-strong text and an accent icon.
        return Button { state.screen = screen } label: {
            HStack(spacing: CU.Space.s) {
                Image(systemName: icon).foregroundStyle(on ? CU.accent : CU.textSecondary).frame(width: 18)
                if !compact {
                    Text(label).fontWeight(on ? .semibold : .regular)
                    Spacer()
                    if label == "Downloads", !state.library.isLive || state.acquisition.activeCount > 0 {
                        Text(state.library.isLive ? String(state.acquisition.activeCount) : "2").font(CU.Font.eyebrow.font).foregroundStyle(CU.onAccent)
                            .padding(.horizontal, CU.Space.s).background(CU.accent, in: Capsule())
                    }
                }
            }
            .font(CU.Font.body.weighted(.regular))
            .foregroundStyle(on ? CU.accentStrong : CU.text)
            .padding(.leading, CU.Space.s + (compact ? 0 : indent)).padding(.trailing, CU.Space.s).frame(height: 32)
            .frame(maxWidth: .infinity)
            .background(on ? CU.accentTint : .clear, in: RoundedRectangle(cornerRadius: CU.Shell.rowRadius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: CU.Shell.rowRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The services status button (M9), Search and the Queue button, top right. The player itself is `CupertinoPlayerBar`, along the bottom.
struct CupertinoToolbar: View {
    let state: AppState
    static let height: CGFloat = 44
    static let centreY: CGFloat = CU.Shell.toolbarTop + height / 2

    var body: some View {
        HStack(spacing: CU.Space.s) {
            Spacer(minLength: 0)
            CupertinoStatusButton(state: state)
            Button { state.palette.open() } label: {
                HStack(spacing: CU.Space.s) {
                    Image(systemName: "magnifyingglass")
                    Text("Search")
                    Spacer(minLength: 0)
                    Text("⌘K")
                        .foregroundStyle(CU.textTertiary)
                }
                .foregroundStyle(CU.textSecondary).padding(.horizontal, CU.Space.m).frame(width: 210, height: 36)
                .contentShape(Capsule())
                .glassEffect(CU.glass, in: Capsule())
            }
            .buttonStyle(.plain).accessibilityLabel("Search and commands").accessibilityHint("Opens the command palette, shortcut command K")

            // The whole circle is the button, not just the icon.
            Button { state.queueOpen.toggle() } label: {
                Image(systemName: "list.bullet").font(CU.Icon.row()).foregroundStyle(state.queueOpen ? CU.accent : CU.text)
                    .frame(width: 40, height: 40).contentShape(Circle()).glassEffect(CU.glass, in: Circle())
            }
            .buttonStyle(.plain).contentShape(Circle()).accessibilityLabel(state.queueOpen ? "Close Queue" : "Queue")
        }
        .frame(height: Self.height)
    }
}

/// Not for me waits a few seconds so it can be undone; failures of Save or a dismissal show here until closed.
struct CupertinoNotice: View {
    let state: AppState
    var body: some View {
        let acq = state.acquisition
        if let p = acq.pending {
            HStack(spacing: CU.Space.s) {
                Text("Not for me: \(p.title)").fontWeight(.semibold).lineLimit(1)
                Button("Undo") { acq.undo() }.buttonStyle(CapsuleButtonStyle(primary: true, small: true))
                Button("Never suggest \(p.artist)") { Task { await acq.neverSuggest() } }.buttonStyle(CapsuleButtonStyle(small: true, outlined: true))
            }
            .font(CU.Font.body.font).padding(.horizontal, CU.Space.m).padding(.vertical, CU.Space.s)
            .glassEffect(CU.glass, in: Capsule())
            .accessibilityElement(children: .contain)
        } else if let n = acq.notice {
            HStack(spacing: CU.Space.s) {
                Text(n).lineLimit(2)
                Button("Dismiss") { acq.clearNotice() }.buttonStyle(CapsuleButtonStyle(small: true))
            }
            .font(CU.Font.body.font).padding(.horizontal, CU.Space.m).padding(.vertical, CU.Space.s)
            .glassEffect(CU.glass, in: Capsule())
        }
    }
}

/// The playing cover or station logo fits the sidebar's column. The connection indicator fills the slot when playback is idle.
struct CupertinoArtworkSlot: View {
    let state: AppState
    private var compact: Bool { state.sidebarCompact }
    private var side: CGFloat { CU.Shell.columnWidth(compact: compact) }
    private var radiusFraction: CGFloat { CU.sidebarRadius / CU.Shell.sidebarWidth }
    private var liveStation: RadioStation? {
        guard let live = state.player.live else { return nil }
        return state.stations.stations.first { $0.id == live.stationID }
    }

    var sidebarClearance: CGFloat {
        guard state.player.current != nil || liveStation != nil else { return 0 }
        return max(0, side + 2 * CU.Shell.inset - CupertinoPlayerBar.height)
    }

    var body: some View {
        if let station = liveStation {
            let line = state.player.liveLine
            let downloadState = state.radioDownloads.state(now: state.player.liveNow)
            RadioLiveArtworkCard(
                station: station,
                coverPath: state.player.liveNow?.coverPath,
                streamQuality: state.player.live?.streamInfo?.displayLabel,
                compact: compact,
                side: side,
                radiusFraction: radiusFraction,
                downloadState: downloadState,
                artistName: line.artist,
                hasSong: line.hasSong,
                onDownload: { state.downloadLiveRadio() },
                onOpenArtist: { if let artist = line.artist { state.openArtist(named: artist) } },
                onOpenAlbum: { state.openLiveAlbum() }
            )
            .shadow(color: CU.shadowInk.opacity(0.28), radius: 10, y: 4)
            .padding(.leading, CU.Shell.inset).padding(.bottom, CU.Shell.inset)
        } else if let c = state.player.current {
            // The large cover turns over on hover and opens the album's booklet on click (Now Playing when it has none).
            PlayerBarCover(artist: c.artist, album: c.album, disc: c.disc, spinning: false, side: side, cornerRadius: side * radiusFraction,
                           showsDisc: false, fallback: { state.screen = .nowPlaying }) {
                CoverView(album: AlbumItem(id: -1, title: c.album, artist: c.artist, year: 0, genre: "", format: "", owned: true, hue: 200, remoteID: c.albumID, coverArt: c.coverArt), px: 600)
            }
            .shadow(color: CU.shadowInk.opacity(0.28), radius: 10, y: 4)
            .padding(.leading, CU.Shell.inset).padding(.bottom, CU.Shell.inset)
        } else {
            HStack(spacing: CU.Space.xs) {
                // A bad connection is danger with its own icon and the label's words; never the accent.
                Image(systemName: state.connectionIsGood ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(state.connectionIsGood ? CU.success : CU.danger).accessibilityHidden(true)
                if !compact { Text(state.connectionLabel).lineLimit(1).minimumScaleFactor(0.8) }
            }
            .font(CU.Font.caption.weighted(.regular)).foregroundStyle(CU.textSecondary)
            .frame(width: side, alignment: compact ? .center : .leading)
            .padding(.leading, CU.Shell.inset + (compact ? 0 : CU.Space.m))
            .padding(.bottom, (CupertinoPlayerBar.height - 14) / 2)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Connection: \(state.connectionLabel)")
            .help(state.connectionLabel)
        }
    }
}
