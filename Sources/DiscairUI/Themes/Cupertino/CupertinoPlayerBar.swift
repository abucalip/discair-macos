import DiscairLibrarian
import SwiftUI

/// The player along the bottom of the window: one rectangle with the artwork, the song, a line in the middle (the synced lyric,
/// or a fact when there are no synced lyrics), the travel buttons, the time and the progress bar. Behind it sit the song's cover,
/// blurred like the album page's, and the song's sound graph as quiet bars from the floor. The buttons keep their size; the bar
/// gives them height.
struct CupertinoPlayerBar: View {
    let state: AppState
    static let height: CGFloat = 92
    @State private var tint: ArtworkTint?
    @State private var titleBlockWidth: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var p: PlayerModel { state.player }
    /// White on a tint (tints are kept dark); the usual ink and glass when nothing is playing.
    /// White ink is used on the song's tint, and on the dark plate a station has (mockup B1); a station never takes the song's tint.
    private var tinted: Bool { p.live != nil || p.preview != nil || tint != nil }
    private var ink: Color { tinted ? CU.onMedia : CU.text }
    private var secondary: Color { tinted ? CU.onMedia.opacity(0.72) : CU.textSecondary }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 16, style: .continuous) }

    var body: some View {
        display
            .padding(.leading, CU.Shell.contentLeading - CU.Shell.sidebarReduction(compact: state.sidebarCompact))
            .padding(.trailing, 16)
            .frame(height: Self.height)
            .foregroundStyle(ink)
            .animation(RenderMode.offscreenScreenshot ? nil : .easeInOut(duration: 0.5), value: tint)
            .task(id: "\(p.current?.albumID ?? "")|\(p.current?.coverArt ?? "")|\(state.artwork.generation)|\(p.current?.albumID.flatMap { state.artwork.choices[$0] } ?? 0)") {
                guard let c = p.current, !(c.coverArt ?? "").isEmpty || !(c.albumID ?? "").isEmpty else { tint = nil; return }
                tint = await state.artwork.tint(albumID: c.albumID, coverArt: c.coverArt)
            }
            // The lyrics of the playing song are read for the middle line, only while that line is switched on.
            .task(id: "\(p.current?.songID ?? "")|\(state.barOptions.showLyrics)|\(state.lyrics.state == .idle)") {
                guard state.barOptions.showLyrics, let c = p.current else { return }
                state.lyrics.show(songID: c.songID, title: c.title)
            }
            .task(id: "\(p.current?.songID ?? "")|\(state.barOptions.showFacts)|\(state.session?.navidrome != nil)") {
                guard state.barOptions.showFacts else { return }
                await state.facts.load(for: p.current, navidrome: state.session?.navidrome, librarian: state.session?.librarian)
            }
            .task(id: "\(p.current?.songID ?? "")|\(state.barOptions.showFacts)") {
                // One new line every 14 seconds while the song plays.
                guard state.barOptions.showFacts, !RenderMode.offscreenScreenshot else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(14))
                    if p.isPlaying { state.facts.advance() }
                }
            }
    }

    private var coverItem: AlbumItem? {
        guard let c = p.current, !(c.coverArt ?? "").isEmpty || !(c.albumID ?? "").isEmpty else { return nil }
        return AlbumItem(id: -1, title: c.album, artist: c.artist, year: 0, genre: "", format: "", owned: true, hue: 200, remoteID: c.albumID, coverArt: c.coverArt)
    }

    /// A painted rectangle, not glass: glass drops its tint when the window is not the active one. The cover's colour is the
    /// ground; the cover itself, blurred as on the album page, goes over it once it has loaded, with a dimming layer so the
    /// white text keeps its contrast.
    @ViewBuilder private var plate: some View {
        if p.live != nil || p.preview != nil {
            LiveStationPlate.gradient.clipShape(shape).overlay(shape.stroke(CU.onMedia.opacity(0.12), lineWidth: 1))
        } else if let tint, !RenderMode.offscreenScreenshot {
            ZStack {
                LinearGradient(colors: [tint.color, ArtworkTint(hue: tint.hue, saturation: tint.saturation, brightness: max(0.2, tint.brightness - 0.1)).color],
                               startPoint: .top, endPoint: .bottom)
                if let cover = coverItem { BlurredArtwork(album: cover, radius: 24); CU.shadowInk.opacity(0.28) }
            }
            .clipShape(shape)
            .overlay(shape.stroke(CU.onMedia.opacity(0.12), lineWidth: 1))
        } else {
            Color.clear.glassEffect(CU.glass, in: shape)
        }
    }

    private var transport: some View {
        HStack(spacing: 8) {
            Button { p.toggleShuffle() } label: { Image(systemName: "shuffle").foregroundStyle(p.shuffle ? CU.accent : ink) }
                .accessibilityLabel(p.shuffle ? "Shuffle, on" : "Shuffle, off")
            Button { p.previous() } label: { Image(systemName: "backward.fill") }.accessibilityLabel("Previous")
            Button { p.togglePlayPause() } label: { Image(systemName: p.isPlaying ? "pause.fill" : "play.fill").font(CU.Icon.transport()) }
                .accessibilityLabel(p.isPlaying ? "Pause" : "Play").disabled(p.current == nil)
            Button { p.next() } label: { Image(systemName: "forward.fill") }.accessibilityLabel("Next").disabled(p.current == nil)
            Button { p.cycleRepeat() } label: {
                Image(systemName: p.repeatMode == .one ? "repeat.1" : "repeat").foregroundStyle(p.repeatMode == .off ? ink : CU.accent)
            }
            .accessibilityLabel("Repeat, \(p.repeatMode.rawValue)")
            SleepTimerMenu(timer: p.sleepTimer, ink: ink)
        }
        .buttonStyle(.plain).font(CU.Icon.row())
    }

    private var display: some View {
        Group {
            if let preview = p.preview { previewRow(preview) }
            else if let live = p.live { liveRow(live) }
            else { barRow }
        }
            // Anywhere on the bar that is not a control opens Now Playing; the controls and links keep their own clicks.
            .contentShape(Rectangle())
            .onTapGesture { if p.preview == nil, p.current != nil || p.live != nil { state.screen = .nowPlaying } }
            .accessibilityAction(named: "Open Now Playing") {
                if p.preview == nil, p.current != nil || p.live != nil { state.screen = .nowPlaying }
            }
    }

    private func previewRow(_ preview: RadioPreviewSession) -> some View {
        let station = preview.station
        let country = [CupertinoRadioExplore.flag(station.countryCode), station.country ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " ")
        let stream = [station.codec, station.bitrate > 0 ? "\(station.bitrate) kbps" : nil]
            .compactMap { $0 }.joined(separator: " ")
        let detail = preview.phase == .unreachable ? preview.status :
            [country, stream, preview.status].filter { !$0.isEmpty }.joined(separator: " · ")
        let addNote = state.radioExplore.actionStationID == station.stationUUID ? state.radioExplore.actionNote : nil
        return HStack(spacing: CU.Space.m) {
            ExploreLogo(station: station, librarian: state.session?.librarian, size: 50)
            VStack(alignment: .leading, spacing: CU.Space.xs) {
                HStack(spacing: CU.Space.s) {
                    LiveBadge(text: "PREVIEW")
                    Text(station.name).font(CU.Font.body.weighted(.semibold)).lineLimit(1)
                }
                Text(detail).font(CU.Font.callout.weighted(.regular)).foregroundStyle(secondary).lineLimit(1)
                if let addNote {
                    Text(addNote).font(CU.Font.caption.weighted(.regular)).foregroundStyle(secondary).lineLimit(1)
                        .help(addNote)
                }
            }
            Spacer(minLength: 0)
            if state.radioExplore.alreadyAdded(station) {
                Text("✓ In My Stations").font(CU.Font.callout.weighted(.regular))
            } else {
                Button {
                    Task { await state.radioExplore.add(station) }
                } label: {
                    Label("Add to My Stations", systemImage: "plus")
                }
                .buttonStyle(CapsuleButtonStyle(small: true))
            }
            Button { p.stopPreview() } label: {
                Image(systemName: "stop.fill").font(CU.Icon.transport())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stop Preview")
        }
        .padding(.horizontal, CU.Space.m)
        .frame(height: 68)
        .background { plate }
        .clipShape(shape)
        .accessibilityElement(children: .contain)
    }

    // MARK: Live station (mockup B1; B2 was dropped, see macos/DESIGN.md)

    private var liveStation: RadioStation? { p.live.flatMap { live in state.stations.stations.first { $0.id == live.stationID } } }

    /// A station is playing: its logo, name, LIVE and the time since tuning in, then previous, stop and next station and the star,
    /// and a 3 pt hairline in place of the progress line. Shuffle, repeat, the lyric and fact line and their switches, the quality
    /// tag, the sound graph and the clock are not drawn: none of them applies to a stream (S2.6).
    private func liveRow(_ live: LiveSession) -> some View {
        HStack(spacing: 16) {
            HStack(spacing: 16) {
                if let station = liveStation { StationLogo(station: station, size: 50, radiusFraction: 0.16) }
                else { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(CU.bgFill).frame(width: 50, height: 50) }
                VStack(alignment: .leading, spacing: 4) {
                    let line = p.liveLine
                    Text(line.headline(station: live.name)).font(CU.Font.body.weighted(.semibold)).lineLimit(1)
                    Group {
                        if live.phaseSentence != nil {
                            LivePhaseText(live: live)
                        } else if let artist = line.artist, line.hasSong {
                            HStack(spacing: 4) {
                                LiveArtistLink(artist: artist, open: state.openArtist(named:)).layoutPriority(1)
                                Text("· \(live.name)")
                            }
                        } else {
                            Text(line.hasSong ? live.name : (line.sentence ?? "On air"))
                        }
                    }
                    .foregroundStyle(secondary).lineLimit(1)
                }
                .font(CU.Font.callout.weighted(.regular)).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minWidth: 150, idealWidth: 270, maxWidth: 380, alignment: .leading).layoutPriority(1)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                PlayingBars(active: live.phase == .playing, color: CU.onMedia, pointSize: CU.Font.callout.size)
                LiveBadge()
            }
            SwiftUI.TimelineView(.periodic(from: .now, by: 1)) { tl in
                Text(live.elapsedText(at: tl.date)).font(CU.Font.callout.weighted(.regular)).monospacedDigit().foregroundStyle(secondary)
            }
            .accessibilityLabel("On air for \(live.elapsedText(at: Date()))")
            barDownload
            liveTransport(live)
        }
        .padding(.horizontal, 16).frame(height: 68)
        .background { plate }
        .overlay(alignment: .bottom) { Rectangle().fill(CU.onMedia.opacity(0.22)).frame(height: 3).accessibilityHidden(true) }
        .clipShape(shape)
        .accessibilityElement(children: .contain)
    }

    /// Download beside the time, only while a song can be asked for or its state is worth showing.
    @ViewBuilder private var barDownload: some View {
        let state = state.radioDownloads.state(now: p.liveNow)
        if state != .none, p.live?.phase == .playing {
            SwiftUI.TimelineView(.periodic(from: .now, by: 1)) { tl in
                DownloadButton(state: state, listeningSeconds: p.liveSongSince.map { DownloadState.listeningSeconds(since: $0, now: tl.date) }, compact: true) {
                    if let id = p.liveNow?.playID { Task { await self.state.radioDownloads.get(playID: id) } }
                }
            }
        }
    }

    private func liveTransport(_ live: LiveSession) -> some View {
        HStack(spacing: 8) {
            Button { p.previous() } label: { Image(systemName: "backward.fill") }
                .accessibilityLabel("Previous station").disabled(state.stations.favourites.count < 2)
            if live.phase == .unreachable { RetryStationButton(player: p) }
            Button { p.stopStation() } label: { Image(systemName: "stop.fill").font(CU.Icon.transport()) }
                .accessibilityLabel("Stop \(live.name)")
            Button { p.next() } label: { Image(systemName: "forward.fill") }
                .accessibilityLabel("Next station").disabled(state.stations.favourites.count < 2)
            if let station = liveStation {
                Button { Task { await state.stations.setFavourite(station, on: !station.favourite) } } label: {
                    Image(systemName: station.favourite ? "star.fill" : "star").foregroundStyle(station.favourite ? CU.accent : ink)
                }
                .accessibilityLabel(station.favourite ? "Favourite, on" : "Favourite, off")
            }
            SleepTimerMenu(timer: p.sleepTimer, ink: ink)
        }
        .buttonStyle(.plain).font(CU.Icon.row())
    }

    /// D8.4: the title block may take up to 40% of the bar width before truncating, leaving the centre fact centred in the
    /// space between the title block and the controls.
    static let titleBlockMinWidth: CGFloat = 150
    static let titleBlockMaxWidthFraction: CGFloat = 0.40

    static func titleBlockMaxWidth(forBarWidth width: CGFloat) -> CGFloat {
        max(titleBlockMinWidth, floor(width * titleBlockMaxWidthFraction))
    }

    private var barRow: some View {
        GeometryReader { g in
            let titleMax = Self.titleBlockMaxWidth(forBarWidth: g.size.width)
            HStack(spacing: 16) {
                nowPlayingButton(maxWidth: titleMax)
                middle
                if let q = p.current?.qualityLabel {
                    CUQualityBadge(text: q, surface: tinted ? .onMedia : .standard)
                        .accessibilityLabel("Quality \(q)")
                }
                if p.current != nil { lineSwitches }
                transport
                PlaybackClock(player: p) { Text("\(PlayerModel.clock($0)) / \(PlayerModel.clock(p.duration))").font(CU.Font.callout.weighted(.regular)).monospacedDigit().foregroundStyle(secondary) }
                    .padding(.leading, 8)
            }
            .padding(.horizontal, 16)
            .frame(width: g.size.width, height: g.size.height)
        }
        .frame(height: 68)
        .onPreferenceChange(TitleBlockWidthKey.self) { titleBlockWidth = $0 }
        .background {
            ZStack {
                plate
                if tint != nil {
                    BarWaveform(player: p, shape: shape,
                                quietLeadingWidth: p.current == nil || titleBlockWidth <= 0 ? 0 : 16 + titleBlockWidth)
                }
            }
        }
        .overlay(alignment: .bottomLeading) {
            BarProgress(player: p, track: ink.opacity(0.18), fill: tint != nil ? CU.onAccent : CU.accent)
            .frame(height: 4).clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 16, bottomTrailingRadius: 16))
        }
        .clipShape(shape)
    }

    @ViewBuilder private func nowPlayingButton(maxWidth: CGFloat) -> some View {
        if let c = p.current {
            CappedWidthLayout(minWidth: Self.titleBlockMinWidth, maxWidth: maxWidth) {
                HStack(spacing: 16) {
                    PlayerBarCover(artist: c.artist, album: c.album, disc: c.disc, spinning: p.isPlaying, side: 50, cornerRadius: 8, flipsAndOpensBooklet: false,
                                   fallback: { state.screen = .nowPlaying }) {
                        CoverView(album: AlbumItem(id: -1, title: c.album, artist: c.artist, year: 0, genre: "", format: "", owned: true, hue: 200, remoteID: c.albumID, coverArt: c.coverArt))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(c.title).font(CU.Font.body.weighted(.semibold)).lineLimit(1)
                        if p.phase == .loading {
                            Text("Loading…").foregroundStyle(secondary).lineLimit(1)
                        } else {
                            // The artist and the album each open their own page; the rest of the bar opens Now Playing.
                            HStack(spacing: 0) {
                                Button { state.openCurrentArtist() } label: { Text(c.artist).lineLimit(1) }
                                    .buttonStyle(.plain).accessibilityLabel("Open artist \(c.artist)")
                                if !c.album.isEmpty {
                                    Text(" — ").fixedSize()
                                    Button { state.openCurrentAlbum() } label: { Text(c.album).lineLimit(1) }
                                        .buttonStyle(.plain).accessibilityLabel("Open album \(c.album)")
                                }
                            }
                            .foregroundStyle(secondary)
                        }
                        if case .failed(let m) = p.phase { CUErrorLine(message: m, onDark: tint != nil).lineLimit(1) }
                    }
                    .font(CU.Font.callout.weighted(.regular))
                }
            }
            .background(GeometryReader { Color.clear.preference(key: TitleBlockWidthKey.self, value: $0.size.width) })
            .layoutPriority(1)
        } else {
            Text("Nothing playing").font(CU.Font.callout.weighted(.regular)).foregroundStyle(secondary)
                .frame(minWidth: Self.titleBlockMinWidth, maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
        }
    }

    // MARK: The line in the middle

    /// What the middle shows now: a synced lyric line, or (with no synced lyrics) a fact, or nothing.
    private enum Line: Equatable { case lyric(Int, String), fact(PlayerFact), none }

    private func line(at position: Double) -> Line {
        let options = state.barOptions
        guard p.current != nil else { return .none }
        if options.showLyrics, state.lyrics.state == .timed {
            // Timed lyrics own the middle: between lines it stays quiet rather than switching to a fact and back.
            if let i = state.lyrics.currentIndex(positionSeconds: position), state.lyrics.lines.indices.contains(i) {
                let text = state.lyrics.lines[i].text.trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { return .lyric(i, text) }
            }
            return .none
        }
        if options.showFacts, let fact = state.facts.current, state.facts.songID == p.current?.songID { return .fact(fact) }
        return .none
    }

    private var middle: some View {
        PlaybackClock(player: p) { position in
            let now = line(at: position)
            ZStack {
                switch now {
                case .lyric(let i, let text):
                    MarqueeLine(reduceMotion: reduceMotion) { Text(text).font(CU.Font.body.weighted(.semibold)).foregroundStyle(ink) }
                        .id("l\(i)").transition(slide).accessibilityElement(children: .ignore).accessibilityLabel("Lyric: \(text)")
                case .fact(let fact):
                    MarqueeLine(reduceMotion: reduceMotion) { factText(fact) }.id(fact.id).transition(slide)
                case .none: Color.clear
                }
            }
            .lineLimit(1).truncationMode(.tail).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity).frame(height: 22).clipped()
            .animation(reduceMotion || RenderMode.offscreenScreenshot ? nil : .easeInOut(duration: 0.45), value: now)
        }
        .frame(maxWidth: .infinity)
    }

    private var slide: AnyTransition {
        reduceMotion ? .identity : .asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .move(edge: .top).combined(with: .opacity))
    }

    @ViewBuilder private func factText(_ fact: PlayerFact) -> some View {
        let label = Text(fact.text).font(CU.Font.callout.weighted(.regular)).foregroundStyle(ink.opacity(0.86))
        if let url = fact.sourceURL {
            Button { NSWorkspace.shared.open(url) } label: { label }.buttonStyle(.plain)
                .help("\(fact.source). Opens the page this comes from.").accessibilityLabel("Fact: \(fact.text). Source \(fact.source). Opens the page")
        } else {
            label.help("Source: \(fact.source)").accessibilityLabel("Fact: \(fact.text). Source \(fact.source)")
        }
    }

    // MARK: The two switches, right of the quality tag

    private var lineSwitches: some View {
        HStack(spacing: 4) {
            switchButton(on: state.barOptions.showLyrics, label: "Lyrics in the player bar") {
                QuoteMark().frame(width: 17, height: 17)
            } toggle: { state.barOptions.showLyrics.toggle() }
            switchButton(on: state.barOptions.showFacts, label: "Facts in the player bar") {
                Image(systemName: "info.circle").font(CU.Icon.row(.medium))
            } toggle: { state.barOptions.showFacts.toggle() }
        }
    }

    private func switchButton<Icon: View>(on: Bool, label: String, @ViewBuilder icon: () -> Icon, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            icon().foregroundStyle(on ? ink : secondary.opacity(0.8))
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(ink.opacity(on ? 0.22 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(on ? "\(label): on" : "\(label): off")
        .accessibilityLabel(label).accessibilityValue(on ? "On" : "Off").accessibilityAddTraits(.isToggle)
    }
}

/// The quote mark of the Android player's Lyrics tab (Material "format quote"), drawn from the same path so the two match.
struct QuoteMark: Shape {
    func path(in rect: CGRect) -> Path {
        let k = min(rect.width, rect.height) / 24
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
        var p = Path()
        for dx: CGFloat in [0, 8] {       // two marks: M6,17 h3 l2,-4 V7 H5 v6 h3 z, then the same moved 8 right
            p.move(to: pt(6 + dx, 17)); p.addLine(to: pt(9 + dx, 17)); p.addLine(to: pt(11 + dx, 13)); p.addLine(to: pt(11 + dx, 7))
            p.addLine(to: pt(5 + dx, 7)); p.addLine(to: pt(5 + dx, 13)); p.addLine(to: pt(8 + dx, 13)); p.closeSubpath()
        }
        return p
    }
}

/// The song's sound graph behind the player bar: thin bars from the floor, played part a little brighter. Kept quiet (under a
/// quarter white, at most half the bar's height) so the text over it stays easy to read. The same 1000 peaks as the seek bar.
struct PlayerBarGraph: View {
    let peaks: [Float]
    let fraction: Double
    var quietLeadingWidth: CGFloat = 0

    static let quietOpacityScale: Double = 0.25
    static let fadeWidth: CGFloat = 24

    /// Static opacity multiplier so the waveform stays quiet behind the leading cover and title/artist/album text block.
    static func opacityScale(atX x: CGFloat, quietLeadingWidth: CGFloat) -> Double {
        guard quietLeadingWidth > 0 else { return 1 }
        if x <= quietLeadingWidth { return quietOpacityScale }
        if x >= quietLeadingWidth + fadeWidth { return 1 }
        return quietOpacityScale + (1 - quietOpacityScale) * Double((x - quietLeadingWidth) / fadeWidth)
    }

    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 3, width: CGFloat = 2
            let count = max(1, Int(size.width / step))
            let floorY = size.height - 4                      // above the 4 pt progress line
            let top = size.height * 0.5
            for i in 0..<count {
                let lo = i * peaks.count / count, hi = max(lo + 1, (i + 1) * peaks.count / count)
                let value = CGFloat(peaks[lo..<min(hi, peaks.count)].max() ?? 0)
                let h = max(1.5, value * top)
                let played = Double(i) / Double(count) <= fraction
                let x = CGFloat(i) * step
                let scale = Self.opacityScale(atX: x, quietLeadingWidth: quietLeadingWidth)
                ctx.fill(Path(roundedRect: CGRect(x: x, y: floorY - h, width: width, height: h), cornerRadius: 4),
                         with: .color(CU.onMedia.opacity((played ? 0.22 : 0.11) * scale)))
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}


/// One line that fits stays centred; one that does not fit scrolls from right to left, over and over with a gap between the
/// two passes, and is cut off cleanly at the left edge of its own frame, so it never runs under the song, artist and album text
/// beside it. With Reduce Motion it stays put and is cut with an ellipsis.
private struct MarqueeWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct MarqueeLine<Content: View>: View {
    let reduceMotion: Bool
    @ViewBuilder var content: Content
    @State private var textWidth: CGFloat = 0
    @State private var start = Date()
    private let gap: CGFloat = 48
    private let speed: Double = 38
    private let pause: Double = 1.4

    var body: some View {
        GeometryReader { g in
            let overflow = textWidth > g.size.width + 0.5 && !reduceMotion
            Group {
                if overflow && RenderMode.offscreenScreenshot {
                    HStack(spacing: gap) { content.fixedSize(); content.fixedSize() }
                        .frame(width: g.size.width, height: g.size.height, alignment: .leading)
                } else if overflow {
                    // Core Animation slides the strip; SwiftUI draws it once. A `TimelineView(.animation)` here re-rendered the
                    // window's display list every frame while a line scrolled (about 10 points of CPU) and delayed the clock tick.
                    MarqueeStrip(strip: HStack(spacing: gap) { content.fixedSize(); content.fixedSize() },
                                 cycle: textWidth + gap, speed: speed, pause: pause, start: start)
                    .frame(width: g.size.width, height: g.size.height, alignment: .leading)
                } else {
                    content.lineLimit(1).truncationMode(.tail)
                        .frame(width: g.size.width, height: g.size.height, alignment: reduceMotion ? .leading : .center)
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .leading)
            .clipped()
        }
        .background(
            content.fixedSize().background(GeometryReader { Color.clear.preference(key: MarqueeWidthKey.self, value: $0.size.width) }).hidden()
        )
        .onPreferenceChange(MarqueeWidthKey.self) { textWidth = $0; start = Date() }
        .frame(height: 22)
    }
}

/// The marquee's moving part: the two copies of the line in an `NSHostingView`, slid right to left by a repeating Core Animation
/// translation (`cycle` points every `cycle / speed` seconds, after holding still for `pause`). The render server moves it, so
/// scrolling costs the main thread nothing per frame. The hosting view does not inherit SwiftUI's environment, so the line's
/// font and colour must be set on the content itself. Clicks land on the line's resting place, which covers the visible line.
private struct MarqueeStrip<Strip: View>: NSViewRepresentable {
    let strip: Strip
    let cycle: CGFloat
    let speed: Double
    let pause: Double
    let start: Date

    final class Host: NSView {
        let hosting: NSHostingView<Strip>
        var key: (CGFloat, Date)?
        init(strip: Strip) {
            hosting = NSHostingView(rootView: strip)
            super.init(frame: .zero)
            wantsLayer = true
            layer?.masksToBounds = true
            hosting.wantsLayer = true
            addSubview(hosting)
        }
        required init?(coder: NSCoder) { nil }
        override var isFlipped: Bool { true }
        override func layout() {
            super.layout()
            let size = hosting.fittingSize
            hosting.frame = CGRect(x: 0, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
        }
    }

    func makeNSView(context: Context) -> Host { Host(strip: strip) }

    func updateNSView(_ view: Host, context: Context) {
        view.hosting.rootView = strip
        view.needsLayout = true
        guard view.key?.0 != cycle || view.key?.1 != start, cycle > 0, let layer = view.hosting.layer else { return }
        view.key = (cycle, start)
        let slide = CABasicAnimation(keyPath: "transform.translation.x")
        slide.fromValue = 0
        slide.toValue = -cycle
        slide.duration = Double(cycle) / speed
        slide.repeatCount = .infinity
        slide.timingFunction = CAMediaTimingFunction(name: .linear)
        slide.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + max(0, pause - Date().timeIntervalSince(start))
        slide.fillMode = .backwards
        layer.removeAnimation(forKey: "marquee")
        layer.add(slide, forKey: "marquee")
    }
}


/// The two readers of the 4 Hz position in the bar, each in its own view so a tick rebuilds only them and not the whole bar
/// (the cover, the disc lookup and the text around it).
private struct TitleBlockWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct BarWaveform: View {
    let player: PlayerModel
    let shape: RoundedRectangle
    var quietLeadingWidth: CGFloat = 0

    var body: some View {
        if let peaks = player.waveform, !peaks.isEmpty {
            PlayerBarGraph(peaks: peaks, fraction: player.fraction, quietLeadingWidth: quietLeadingWidth).clipShape(shape)
        }
    }
}

private struct BarProgress: View {
    let player: PlayerModel
    let track: Color
    let fill: Color

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(track)
                Rectangle().fill(fill).frame(width: g.size.width * player.fraction)
            }
        }
    }
}

/// Places a single child at its natural width, capped at `maxWidth` (and at least `minWidth`) so short titles hug their
/// text while long titles grow up to 40% of the player bar before truncating (D8.4).
struct CappedWidthLayout: Layout {
    let minWidth: CGFloat
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let cap = min(proposal.width ?? maxWidth, maxWidth)
        let natural = child.sizeThatFits(ProposedViewSize(width: cap, height: proposal.height))
        return CGSize(width: min(max(natural.width, min(minWidth, cap)), cap), height: natural.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        child.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading,
                    proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}
