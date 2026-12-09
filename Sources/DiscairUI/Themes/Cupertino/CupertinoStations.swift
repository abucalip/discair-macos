import DiscairLibrarian
import SwiftUI

/// The Radio header and its Stations, Explore and Heard panes.
struct CupertinoStations: View {
    let state: AppState
    @State private var selectedID: String?
    @State private var editingTags: RadioStation?
    @State private var addingStation = false
    @State private var editingStation: RadioStation?
    @State private var deletingStation: RadioStation?
    @State private var deleteBusy = false
    @State private var deleteProblem: String?

    init(state: AppState, selected: String? = nil) {
        self.state = state
        _selectedID = State(initialValue: selected)
    }

    private var model: StationsModel { state.stations }
    private var player: PlayerModel { state.player }

    /// Below this content width the Heard sidebar moves under the list.
    static let sideBySideWidth: CGFloat = 880
    static let panelWidth: CGFloat = 330

    var body: some View {
        GeometryReader { geo in
            let sideBySide = geo.size.width >= Self.sideBySideWidth
            VStack(alignment: .leading, spacing: CU.Space.m) {
                header
                if let note = model.actionNote { noteLine(note) }
                if let deleteProblem { noteLine(deleteProblem) }
                if model.pane == .explore {
                    CupertinoRadioExplore(player: state.player, model: state.radioExplore, librarian: state.session?.librarian, wide: sideBySide)
                } else if model.pane == .heard {
                    heardContent(sideBySide: sideBySide)
                } else {
                    stationsPage(wide: sideBySide)
                }
            }
            .padding(.horizontal, CU.Space.xl)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .sheet(item: $editingStation) { station in
            let autoDetected = model.nowByID[station.id]?.metadataSource == "auto"
                || (state.player.live?.stationID == station.id && state.player.liveNow?.metadataSource == "auto")
            StationDetailsSheet(station: station, autoDetectedMetadata: autoDetected) { draft in
                await state.editStation(station, draft: draft)
            }
            .tint(CU.accent)
        }
        .alert("Delete station?", isPresented: Binding(
            get: { deletingStation != nil },
            set: { if !$0 { deletingStation = nil } }
        ), presenting: deletingStation) { station in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { delete(station) }
        } message: { station in
            Text("“\(station.name)” will be removed from Navidrome.")
        }
    }

    private func delete(_ station: RadioStation) {
        guard !deleteBusy else { return }
        deleteBusy = true
        deleteProblem = nil
        Task {
            deleteProblem = await state.deleteStation(station)
            if deleteProblem == nil, selectedID == station.id { selectedID = nil }
            deleteBusy = false
        }
    }

    // MARK: Header and chips

    private var header: some View {
        Group {
            if model.pane == .explore {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .bottom, spacing: CU.Space.m) {
                        headerTitle.fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 0)
                        headerActions.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: CU.Space.s) {
                        headerTitle
                        headerActions.fixedSize().frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            } else {
                HStack(alignment: .top, spacing: CU.Space.m) {
                    headerTitle
                    Spacer(minLength: 0)
                    headerActions.padding(.top, CU.Space.s)
                }
            }
        }
        .padding(.top, CU.Space.xs)
    }

    private var headerTitle: some View {
        VStack(alignment: .leading, spacing: CU.Space.xs) {
            Text("Radio").cuRole(CU.Font.largeTitle).foregroundStyle(CU.text).accessibilityAddTraits(.isHeader)
            if let summary {
                Text(summary).cuRole(model.pane == .explore ? CU.Font.callout : CU.Font.body)
                    .foregroundStyle(CU.textSecondary)
            }
        }
    }

    private var headerActions: some View {
        HStack(spacing: CU.Space.s) {
            if model.pane == .stations { addStationButton }
            if model.pane == .explore {
                Button { state.radioExplore.surpriseMe() } label: {
                    RadioQuietChip { Label("Surprise me", systemImage: "die.face.5") }
                }
                .buttonStyle(.plain)
            }
            CUSegmented(StationsModel.Pane.allCases.map { (value: $0, label: $0.rawValue) },
                        selection: Binding(get: { model.pane }, set: { model.pane = $0 }), accessibilityName: "Radio view")
        }
    }

    private var addStationButton: some View {
        Button { addingStation = true } label: {
            HStack(spacing: 6) { Image(systemName: "plus"); Text("Add station") }
        }
        .buttonStyle(CapsuleButtonStyle(small: true, outlined: true))
        .accessibilityLabel("Add station")
        .sheet(isPresented: $addingStation) {
            StationDetailsSheet { draft in await state.addStation(draft) }
                .tint(CU.accent)
        }
    }

    private var summary: String? {
        if model.pane == .explore {
            guard let count = state.radioExplore.hub?.stats.stations else { return "Radio Browser" }
            let stations = count == 1 ? "1 working station" : "\(count.formatted()) working stations"
            return "\(stations) · Radio Browser"
        }
        if model.pane == .heard { let n = state.radioPlays.count; return n == 0 ? nil : (n == 1 ? "1 track heard" : "\(n) tracks heard") }
        guard model.phase == .loaded, !model.isEmpty else { return nil }
        let n = model.stations.count
        let favs = model.favourites.count
        let stationsPart = n == 1 ? "1 station" : "\(n) stations"
        guard favs > 0 else { return stationsPart }
        let favPart = favs == 1 ? "1 favourite" : "\(favs) favourites"
        return "\(stationsPart) · \(favPart)"
    }

    private var filterBar: some View {
        let tags = model.tagChips
        let limit = min(tags.count, StationsModel.maximumInlineTags)
        return HStack(spacing: 6) {
            ViewThatFits(in: .horizontal) {
                ForEach((0...limit).reversed(), id: \.self) { count in
                    filterChips(tags, limit: count)
                }
            }
            Spacer(minLength: 0)
            sortMenu
            layoutToggle
        }
    }

    private func filterChips(_ tags: [StationRules.Chip], limit: Int) -> some View {
        let (visible, overflow) = StationsModel.splitTags(tags, limit: limit)
        return HStack(spacing: 6) {
            filterChip("All", accessibilityName: "All stations",
                       selected: model.tagFilter == nil && !model.favouritesOnly) { model.select(tag: nil) }
            filterChip("Favourites", accessibilityName: "Favourite stations",
                       selected: model.favouritesOnly) { model.selectFavourites() }
            ForEach(visible) { chip in
                filterChip(chip.label, accessibilityName: "Tag \(chip.label)", selected: isSelected(chip)) {
                    model.select(tag: chip.tag)
                }
            }
            if !overflow.isEmpty { overflowMenu(overflow) }
        }
        .fixedSize()
    }

    private func filterChip(_ title: String, accessibilityName: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            RadioQuietChip(selected: selected) { Text(title) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityName)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func isSelected(_ chip: StationRules.Chip) -> Bool {
        chip.tag?.lowercased() == model.tagFilter?.lowercased()
    }

    private func overflowMenu(_ chips: ArraySlice<StationRules.Chip>) -> some View {
        let selected = chips.first(where: isSelected)
        return Menu {
            ForEach(chips) { chip in
                Button { model.select(tag: chip.tag) } label: {
                    if isSelected(chip) {
                        Label(chip.label, systemImage: "checkmark")
                    } else {
                        Text(chip.label)
                    }
                }
                .accessibilityAddTraits(isSelected(chip) ? .isSelected : [])
            }
        } label: {
            menuChip("+\(chips.count)", selected: selected != nil)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .accessibilityLabel("More tags")
        .accessibilityValue(selected?.label ?? "\(chips.count) more tags")
        .help(selected.map { "Tag: \($0.label)" } ?? "More tags")
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort stations", selection: Binding(get: { model.sort }, set: { model.sort = $0 })) {
                ForEach(StationsModel.Sort.allCases, id: \.self) { sort in
                    Text(sort.rawValue).tag(sort)
                }
            }
            .pickerStyle(.inline)
        } label: {
            menuChip(model.sort.rawValue)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Sort stations")
        .accessibilityValue(model.sort.rawValue)
    }

    private var layoutToggle: some View {
        HStack(spacing: 2) {
            layoutButton(.grid, icon: "square.grid.2x2", label: "Grid view")
            layoutButton(.list, icon: "list.bullet", label: "List view")
        }
        .padding(2)
        .background(CU.bgFill, in: Capsule())
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Station layout")
    }

    private func layoutButton(_ layout: StationsModel.Layout, icon: String, label: String) -> some View {
        let selected = model.layout == layout
        return Button { model.layout = layout } label: {
            Image(systemName: icon)
                .font(CU.Icon.small(.semibold))
                .foregroundStyle(selected ? CU.content : CU.textSecondary)
                .frame(width: 24, height: 20)
                .background(selected ? CU.text : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(label)
    }

    private func menuChip(_ title: String, selected: Bool = false) -> some View {
        RadioQuietChip(selected: selected) {
            HStack(spacing: CU.Space.xs) {
                Text(title)
                Image(systemName: "chevron.down").font(CU.Icon.small(.semibold)).accessibilityHidden(true)
            }
        }
    }

    private func noteLine(_ note: String) -> some View {
        Text(note).cuRole(CU.Font.callout).foregroundStyle(CU.danger).accessibilityLabel("Problem: \(note)")
    }

    // MARK: Body

    @ViewBuilder private func heardContent(sideBySide: Bool) -> some View {
        if sideBySide {
            HStack(alignment: .top, spacing: CU.Space.l) {
                ScrollView { HeardList(state: state).pageBottomClearance() }.scrollEdgeEffectStyle(.hard, for: .top)
                ScrollView { OnAirPanel(state: state).pageBottomClearance() }.frame(width: Self.panelWidth).scrollEdgeEffectStyle(.hard, for: .top)
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: CU.Space.m) {
                    HeardList(state: state)
                    OnAirPanel(state: state)
                }
                .pageBottomClearance()
            }
            .scrollEdgeEffectStyle(.hard, for: .top)
        }
    }

    private func stationsPage(wide: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CU.Space.m) {
                if let live = player.live {
                    StationsNowPlayingHero(state: state, live: live, wide: wide)
                        .id(live.stationID)
                } else if let notice = player.notice {
                    noteLine(notice)
                }
                if model.phase == .loaded, !model.isEmpty { filterBar }
                stationsContent
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .pageBottomClearance()
        }
        .scrollEdgeEffectStyle(.hard, for: .top)
    }

    @ViewBuilder private var stationsContent: some View {
        switch model.phase {
        case .idle, .loading:
            Text("Reading the stations…").cuRole(CU.Font.body).foregroundStyle(CU.textSecondary).padding(.top, CU.Space.s)
        case .failed(let message, let retryable):
            VStack(alignment: .leading, spacing: CU.Space.s) {
                Text(message).cuRole(CU.Font.body).foregroundStyle(CU.textSecondary)
                if retryable { Button("Try again") { Task { await model.reload() } }.buttonStyle(CapsuleButtonStyle(small: true, outlined: true)) }
            }
            .padding(.top, CU.Space.s)
        case .loaded where model.isEmpty:
            VStack(alignment: .leading, spacing: CU.Space.s) {
                Text("No stations yet. Add one in Navidrome and it appears here.")
                    .cuRole(CU.Font.body).foregroundStyle(CU.textSecondary)
                Button("Explore stations") { model.pane = .explore }
                    .buttonStyle(CapsuleButtonStyle(small: true, outlined: true))
            }
            .padding(.top, CU.Space.s)
        case .loaded:
            stationsSections
        }
    }

    private var stationsSections: some View {
        let partition = model.partitionedVisibleStations
        let ordered = partition.ordered
        return VStack(alignment: .leading, spacing: CU.Space.l) {
            if partition.isEmpty, model.favouritesOnly {
                Text("No favourite stations yet.")
                    .cuRole(CU.Font.body).foregroundStyle(CU.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, CU.Space.s)
            }
            if !partition.favourites.isEmpty {
                VStack(alignment: .leading, spacing: CU.Space.s) {
                    RadioSectionLabel("Favourites")
                    if model.layout == .grid {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 18)], spacing: 18) {
                            ForEach(partition.favourites) { station in
                                stationTile(station)
                            }
                        }
                    } else {
                        compactStationList(partition.favourites)
                    }
                }
            }
            if !partition.others.isEmpty {
                VStack(alignment: .leading, spacing: CU.Space.s) {
                    RadioSectionLabel("All stations")
                    compactStationList(partition.others)
                }
            }
        }
        .padding(.top, CU.Space.xs)
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.downArrow) { move(by: 1, in: ordered) }
        .onKeyPress(.upArrow) { move(by: -1, in: ordered) }
        .onKeyPress(.return) {
            guard let station = ordered.first(where: { $0.id == selectedID }) else { return .ignored }
            if player.live?.stationID != station.id { player.playStation(station) }
            return .handled
        }
        .sheet(item: $editingTags) { station in
            StationTagsSheet(station: station) { tags in Task { await model.setTags(station, to: tags) } }
                .tint(CU.accent)
        }
    }

    private func compactStationList(_ stations: [RadioStation]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(stations) { station in
                stationCompactRow(station)
            }
        }
    }

    private func stationTile(_ station: RadioStation) -> some View {
        let playing = player.live?.stationID == station.id
        return RadioArtworkTile(
            station: station,
            lastPlayed: model.shortLastPlayed(for: station),
            isPlaying: playing
        ) {
            selectedID = station.id
            if !playing { player.playStation(station) }
        }
        .contextMenu { stationMenu(for: station) }
        .accessibilityAction(named: "Edit Station") { editingStation = station }
        .accessibilityAction(named: "Edit Tags") { editingTags = station }
        .accessibilityAction(named: station.favourite ? "Remove from Favourites" : "Add to Favourites") {
            Task { await model.setFavourite(station, on: !station.favourite) }
        }
        .accessibilityAction(named: "Delete Station") { if !deleteBusy { deletingStation = station } }
    }

    private func stationCompactRow(_ station: RadioStation) -> some View {
        let playing = player.live?.stationID == station.id
        let selected = station.id == selectedID && !playing
        let tag = StationRules.displayTag(station.tags.first) ?? ""
        return RadioCompactStationRow(
            name: station.name,
            detail: tag,
            trailingDetail: model.shortLastPlayed(for: station),
            isPlaying: playing,
            isSelected: selected,
            select: {
                selectedID = station.id
                if !playing { player.playStation(station) }
            }
        ) {
            StationLogo(station: station, size: 32, radiusFraction: 6.0 / 32)
        } accessory: {
            Button {
                Task { await model.setFavourite(station, on: !station.favourite) }
            } label: {
                Image(systemName: station.favourite ? "star.fill" : "star")
                    .font(CU.Icon.small(.semibold))
                    .foregroundStyle(station.favourite ? CU.textSecondary : CU.textTertiary)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(station.favourite ? "Remove \(station.name) from Favourites" : "Add \(station.name) to Favourites")
        }
        .contextMenu { stationMenu(for: station) }
        .accessibilityAction(named: "Edit Station") { editingStation = station }
        .accessibilityAction(named: "Edit Tags") { editingTags = station }
        .accessibilityAction(named: station.favourite ? "Remove from Favourites" : "Add to Favourites") {
            Task { await model.setFavourite(station, on: !station.favourite) }
        }
        .accessibilityAction(named: "Delete Station") { if !deleteBusy { deletingStation = station } }
    }

    @ViewBuilder private func stationMenu(for station: RadioStation) -> some View {
        Button("Edit Station…") { editingStation = station }
        Button("Edit Tags…") { editingTags = station }
        Button(station.favourite ? "Remove from Favourites" : "Add to Favourites") {
            Task { await model.setFavourite(station, on: !station.favourite) }
        }
        Divider()
        Button("Delete Station…", role: .destructive) { deletingStation = station }.disabled(deleteBusy)
    }

    private func move(by step: Int, in shown: [RadioStation]) -> KeyPress.Result {
        guard !shown.isEmpty else { return .ignored }
        let current = shown.firstIndex { $0.id == selectedID }
        let next = min(max((current ?? (step > 0 ? -1 : shown.count)) + step, 0), shown.count - 1)
        selectedID = shown[next].id
        return .handled
    }
}

/// The Stations page's full-width playback card. The Heard pane keeps its own On Air sidebar.
struct StationsNowPlayingHero: View {
    let state: AppState
    let live: LiveSession
    let wide: Bool

    private struct Artwork {
        let image: NSImage
        let tint: ArtworkTint?
        let isCover: Bool

        init(_ image: NSImage, isCover: Bool) {
            self.image = image
            tint = ArtworkTint.from(image)
            self.isCover = isCover
        }
    }

    @Environment(\.stationLogos) private var logos
    @State private var artwork: Artwork?

    private var player: PlayerModel { state.player }
    private var downloads: RadioDownloads { state.radioDownloads }
    private var station: RadioStation? { state.stations.stations.first { $0.id == live.stationID } }
    private var coverPath: String { player.liveNow?.coverPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }

    private var cachedArtwork: Artwork? {
        if !coverPath.isEmpty, let cover = logos?.cachedCover(path: coverPath) {
            return Artwork(cover, isCover: true)
        }
        return logos?.cached(station: live.stationID, size: .large).map { Artwork($0, isCover: false) }
    }

    var body: some View {
        let shown = artwork ?? cachedArtwork
        let shape = RoundedRectangle(cornerRadius: 14)
        Group {
            if wide {
                HStack(alignment: .top, spacing: 22) {
                    nowPlaying(shown)
                    recentlyHeard
                        .padding(.leading, 20)
                        .frame(width: 330)
                        .overlay(alignment: .leading) { Rectangle().fill(CU.separator).frame(width: 1) }
                }
            } else {
                VStack(alignment: .leading, spacing: CU.Space.m) {
                    nowPlaying(shown)
                    Divider().overlay(CU.separator)
                    recentlyHeard
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            shape.fill(CU.bgPanel)
            if let tint = shown?.tint {
                shape.fill(LinearGradient(stops: [
                    .init(color: tint.color.opacity(0.28), location: 0),
                    .init(color: CU.bgPanel, location: 0.72),
                ], startPoint: .topLeading, endPoint: .trailing))
            }
        }
        .overlay { shape.strokeBorder(CU.separator, lineWidth: 1).allowsHitTesting(false).accessibilityHidden(true) }
        .environment(\.cuInPanel, true)
        .task(id: "\(live.stationID)|\(coverPath)|\(logos?.generation ?? 0)") { await loadArtwork() }
        .accessibilityElement(children: .contain)
    }

    private func loadArtwork() async {
        guard let logos else { return }
        let path = coverPath
        if !path.isEmpty, let cover = logos.cachedCover(path: path) {
            artwork = Artwork(cover, isCover: true)
            return
        }

        artwork = cachedArtwork
        if !path.isEmpty, let cover = await logos.cover(path: path) {
            if !Task.isCancelled { artwork = Artwork(cover, isCover: true) }
            return
        }
        guard !Task.isCancelled, artwork == nil else { return }
        let logo = await logos.logo(station: live.stationID, size: .large)
        if !Task.isCancelled { artwork = logo.map { Artwork($0, isCover: false) } }
    }

    private func nowPlaying(_ artwork: Artwork?) -> some View {
        HStack(spacing: 22) {
            RoundedRectangle(cornerRadius: 10)
                .fill(CU.bgFillOnPanel)
                .overlay {
                    if let artwork {
                        Image(nsImage: artwork.image)
                            .resizable()
                            .aspectRatio(contentMode: artwork.isCover ? .fill : .fit)
                            .padding(artwork.isCover ? 0 : StationLogo.logoPadding(for: artwork.image.size))
                    }
                }
                .frame(width: 120, height: 120)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: CU.Space.xs) {
                if live.phase == .playing { liveIndicator }
                Text(live.name).cuRole(CU.Font.title1).foregroundStyle(CU.text).lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                songLine
                actions.padding(.top, CU.Space.xs)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 120)
    }

    private var liveIndicator: some View {
        SwiftUI.TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let elapsed = live.elapsedText(at: timeline.date)
            HStack(spacing: CU.Space.xs) {
                Circle().fill(CU.accentStrong).frame(width: 6, height: 6)
                Text("LIVE · \(elapsed)").font(CU.Font.caption.weighted(.bold)).tracking(0.8).monospacedDigit()
            }
            .foregroundStyle(CU.accentStrong)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("On air for \(elapsed)")
        }
    }

    @ViewBuilder private var songLine: some View {
        let line = player.liveLine
        Group {
            if live.phase != .playing {
                LivePhaseText(live: live)
            } else if line.hasSong, let title = line.title {
                HStack(spacing: CU.Space.xs) {
                    Text(title).layoutPriority(1)
                    if let artist = line.artist {
                        Text("—").accessibilityHidden(true)
                        LiveArtistLink(artist: artist, open: state.openArtist(named:))
                    }
                }
                .help([title, line.artist].compactMap { $0 }.joined(separator: " — "))
            } else {
                if let raw = line.title { Text(raw) }
                if let sentence = line.sentence { Text(sentence) }
            }
        }
        .font(CU.Font.body.font)
        .foregroundStyle(CU.textSecondary)
        .lineLimit(1)
    }

    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: CU.Space.s) {
                transport
                liveDownload
            }
            .fixedSize()
            VStack(alignment: .leading, spacing: CU.Space.s) {
                transport
                liveDownload
            }
        }
    }

    private var transport: some View {
        HStack(spacing: CU.Space.s) {
            if live.phase == .unreachable {
                heroButton("Retry", icon: "arrow.clockwise", action: player.retryStation)
                    .accessibilityLabel("Retry \(live.name)")
            }
            heroButton("Stop", icon: "stop.fill", action: player.stopStation)
                .accessibilityLabel("Stop \(live.name)")
            if let station {
                heroButton("Favourite", icon: station.favourite ? "star.fill" : "star") {
                    Task { await state.stations.setFavourite(station, on: !station.favourite) }
                }
                .accessibilityLabel("Favourite \(station.name)")
                .accessibilityValue(station.favourite ? "On" : "Off")
            }
        }
    }

    private func heroButton(_ title: LocalizedStringKey, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(CU.Font.callout.weighted(.semibold))
                .foregroundStyle(CU.text)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(CU.bgFillOnPanel, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    @ViewBuilder private var liveDownload: some View {
        if live.phase == .playing {
            let download = downloads.state(now: player.liveNow)
            if download == .waiting {
                SwiftUI.TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    let seconds = player.liveSongSince.map { DownloadState.listeningSeconds(since: $0, now: timeline.date) }
                    Label(download.label(listeningSeconds: seconds) ?? "Listening", systemImage: "circle.dotted")
                        .font(CU.Font.callout.font).foregroundStyle(CU.textSecondary).monospacedDigit()
                        .help(HeardRules.thresholdNote)
                }
            } else if download != .none, let playID = player.liveNow?.playID {
                downloadGlyph(download, playID: playID, artist: player.liveNow?.artist, title: player.liveLine.title ?? live.name)
            }
        }
    }

    private var recentlyHeard: some View {
        let plays = HeardRules.latest(on: live.name, in: state.radioPlays, excluding: player.liveNow?.playID)
        return VStack(alignment: .leading, spacing: CU.Space.xs) {
            RadioSectionLabel("Recently heard")
            if plays.isEmpty {
                Text("Nothing heard yet on this station.").cuRole(CU.Font.callout).foregroundStyle(CU.textSecondary)
                    .padding(.vertical, CU.Space.xs)
            }
            VStack(spacing: 0) {
                ForEach(plays) { play in
                    HStack(spacing: CU.Space.s) {
                        Text(play.title).foregroundStyle(CU.text).lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .help(HeardRules.spoken(play, showStation: false))
                        Text(HeardRules.timeText(play)).foregroundStyle(CU.textSecondary).monospacedDigit()
                            .fixedSize()
                        downloadGlyph(state.downloadState(playID: play.id), playID: play.id, artist: play.artist, title: play.title)
                    }
                    .font(CU.Font.callout.font)
                    Rectangle().fill(CU.separator).frame(height: 1).accessibilityHidden(true)
                }
            }
            Button { state.stations.pane = .heard } label: {
                HStack(spacing: CU.Space.xs) {
                    Text("All heard tracks").font(CU.Font.callout.weighted(.semibold))
                    Image(systemName: "chevron.right").font(CU.Font.caption.weighted(.semibold)).accessibilityHidden(true)
                }
                .foregroundStyle(CU.textSecondary)
                .padding(.vertical, CU.Space.xs)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func downloadGlyph(_ download: DownloadState, playID: Int, artist: String?, title: String) -> some View {
        if let status = Self.downloadGlyph(for: download) {
            let sentence = downloads.sentence(for: playID)
            let label = "\(status.label): \(title)"
            let icon = Image(systemName: status.icon)
                .font(CU.Icon.small(.semibold))
                .foregroundStyle(download == .failed ? CU.danger : CU.textSecondary)
                .frame(width: 24, height: 26)
                .contentShape(Rectangle())
            if download.isEnabled {
                Button { state.downloadRadio(playID: playID, artist: artist, title: title) } label: { icon }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label)
                    .accessibilityHint(sentence ?? "")
                    .help(sentence.map { "\(status.label) · \($0)" } ?? status.label)
            } else {
                icon.accessibilityLabel(label).accessibilityHint(sentence ?? "").help(sentence ?? status.label)
            }
        }
    }

    static func downloadGlyph(for state: DownloadState) -> (icon: String, label: String)? {
        switch state {
        case .ready: ("arrow.down", "Download")
        case .working: ("clock", "Queuing download")
        case .done: ("checkmark", "Download requested")
        case .owned: ("checkmark.circle", "Already in your library")
        case .failed: ("arrow.clockwise", "Retry download")
        case .waiting, .none: nil
        }
    }
}

/// The Heard pane’s On Air sidebar.
struct OnAirPanel: View {
    let state: AppState
    private var player: PlayerModel { state.player }
    private var stations: StationsModel { state.stations }
    private var downloads: RadioDownloads { state.radioDownloads }

    var body: some View {
        if let live = player.live {
            VStack(alignment: .leading, spacing: CU.Space.m) {
                hero(live)
                OnAirHeard(state: state, live: live)
            }
        } else {
            VStack(alignment: .leading, spacing: CU.Space.s) {
                Text("On air").cuRole(CU.Font.eyebrow).textCase(.uppercase).foregroundStyle(CU.textSecondary)
                Text(player.notice ?? "Nothing playing. Choose a station.").cuRole(CU.Font.body)
                    .foregroundStyle(player.notice == nil ? CU.textSecondary : CU.danger)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(CU.bgPanel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityElement(children: .combine)
        }
    }

    private func hero(_ live: LiveSession) -> some View {
        let station = stations.stations.first { $0.id == live.stationID }
        return HStack(spacing: 16) {
            if station != nil || (player.liveNow?.coverPath?.isEmpty == false) {
                LiveStationArtwork(station: station, coverPath: player.liveNow?.coverPath, size: 96)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    LiveBadge()
                    SwiftUI.TimelineView(.periodic(from: .now, by: 1)) { tl in
                        Text("On air for \(live.elapsedText(at: tl.date))").cuRole(CU.Font.callout).monospacedDigit()
                            .foregroundStyle(CU.onMedia.opacity(0.85)).lineLimit(1)
                    }
                }
                Text(live.name).cuRole(CU.Font.title2).foregroundStyle(CU.onMedia).lineLimit(2)
                if live.phase == .playing {
                    LiveSongBlock(player: player, downloads: downloads, openArtist: state.openArtist(named:), download: state.downloadLiveRadio)
                }
                else if live.phaseSentence != nil { LivePhaseText(live: live, role: CU.Font.callout).foregroundStyle(CU.onMedia.opacity(0.85)) }
                HStack(spacing: 8) {
                    if live.phase == .unreachable { RetryStationButton(player: player) }
                    Button { player.stopStation() } label: {
                        HStack(spacing: 6) { Image(systemName: "stop.fill"); Text("Stop").cuRole(CU.Font.callout).fontWeight(.semibold) }.foregroundStyle(CU.onMedia)
                            .frame(minWidth: LiveButtonWidth.value)
                            .padding(.horizontal, 12).padding(.vertical, 4)
                            .background(CU.onMedia.opacity(0.2), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Stop \(live.name)")
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LiveStationPlate.gradient.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)))
        .accessibilityElement(children: .contain)
    }
}

/// Shared form for adding a station and editing its original stream address.
struct StationDetailsSheet: View {
    private let editing: Bool
    private let autoDetectedMetadata: Bool
    private let save: (StationRules.NewStation) async -> String?
    @State private var name: String
    @State private var streamURL: String
    @State private var homepageURL: String
    @State private var metadataURL: String
    @State private var problem: String?
    @State private var busy = false
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool

    init(station: RadioStation? = nil, autoDetectedMetadata: Bool = false, save: @escaping (StationRules.NewStation) async -> String?) {
        editing = station != nil
        self.autoDetectedMetadata = autoDetectedMetadata
        self.save = save
        _name = State(initialValue: station?.name ?? "")
        _streamURL = State(initialValue: station?.streamURL ?? "")
        _homepageURL = State(initialValue: station?.homepageURL ?? "")
        _metadataURL = State(initialValue: station?.metadataURL ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CU.Space.m) {
            Text(editing ? "Edit station" : "Add station").cuRole(CU.Font.title2).foregroundStyle(CU.text).accessibilityAddTraits(.isHeader)
            field("Name", text: $name, prompt: "FIP").focused($nameFocused)
            field("Stream URL", text: $streamURL, prompt: "https://stream.example.com/live")
            field("Internet address", text: $homepageURL, prompt: "https://example.com (optional)")
            if editing {
                VStack(alignment: .leading, spacing: CU.Space.xs) {
                    field("Metadata URL", text: $metadataURL, prompt: "Optional RSS or live metadata URL")
                    if metadataURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && autoDetectedMetadata {
                        Text("Auto-detected from stream URL")
                            .cuRole(CU.Font.callout)
                            .foregroundStyle(CU.textSecondary)
                    }
                }
            }
            if let problem {
                Text(problem).cuRole(CU.Font.callout).foregroundStyle(CU.danger).accessibilityLabel("Problem: \(problem)")
            }
            HStack(spacing: CU.Space.s) {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(CapsuleButtonStyle()).keyboardShortcut(.cancelAction).disabled(busy)
                Button(editing ? (busy ? "Saving…" : "Save") : (busy ? "Adding…" : "Add")) { submit() }
                    .buttonStyle(CapsuleButtonStyle(primary: true)).keyboardShortcut(.defaultAction).disabled(busy)
            }
        }
        .padding(CU.Space.l)
        .frame(width: 420)
        .background(CU.bgPanel)
        .foregroundStyle(CU.text)
        .interactiveDismissDisabled(busy)
        .onAppear { nameFocused = true }
    }

    private func field(_ label: String, text: Binding<String>, prompt: String) -> some View {
        VStack(alignment: .leading, spacing: CU.Space.xs) {
            Text(label).cuRole(CU.Font.callout).foregroundStyle(CU.textSecondary)
            TextField(label, text: text, prompt: Text(prompt))
                .textFieldStyle(.plain).labelsHidden().font(.system(size: CU.Font.body.size)).foregroundStyle(CU.text)
                .autocorrectionDisabled()
                .padding(CU.Space.s)
                .background(CU.content, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(CU.separator, lineWidth: 1))
                .accessibilityLabel(label)
        }
    }

    private func submit() {
        switch StationRules.newStation(name: name, streamURL: streamURL, homepageURL: homepageURL, metadataURL: editing ? metadataURL : "") {
        case .failure(let p): problem = p.message
        case .success(let draft):
            problem = nil; busy = true
            Task {
                let result = await save(draft)
                busy = false
                if let result { problem = result } else { dismiss() }
            }
        }
    }
}

/// Edit Tags (E5): the station's tags as removable chips and a field. Return adds a tag, Save sends the whole list, Cancel closes.
struct StationTagsSheet: View {
    let station: RadioStation
    let save: ([String]) -> Void
    @State private var draft: TagDraft
    @Environment(\.dismiss) private var dismiss
    @FocusState private var fieldFocused: Bool

    init(station: RadioStation, save: @escaping ([String]) -> Void) {
        self.station = station
        self.save = save
        _draft = State(initialValue: TagDraft(tags: station.tags))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CU.Space.m) {
            VStack(alignment: .leading, spacing: CU.Space.xs) {
                Text("Edit tags").cuRole(CU.Font.title2).foregroundStyle(CU.text).accessibilityAddTraits(.isHeader)
                Text(station.name).cuRole(CU.Font.callout).foregroundStyle(CU.textSecondary).lineLimit(1)
            }
            VStack(alignment: .leading, spacing: CU.Space.s) {
                FlowTags(tags: draft.tags) { tag in draft.remove(tag) }
                TextField(draft.isFull ? "The list is full" : "Add a tag, then press Return", text: $draft.typed)
                    .textFieldStyle(.plain).font(.system(size: CU.Font.body.size)).foregroundStyle(CU.text)
                    .focused($fieldFocused)
                    .onSubmit { draft.commitTyped(); fieldFocused = true }
                    .accessibilityLabel("New tag")
            }
            .padding(CU.Space.s)
            .background(CU.content, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(CU.separator, lineWidth: 1))
            if let problem = draft.problem {
                Text(problem.message).cuRole(CU.Font.callout).foregroundStyle(CU.danger).accessibilityLabel("Problem: \(problem.message)")
            } else {
                Text("\(draft.countLine). Up to \(StationRules.maxTagLength) characters each.").cuRole(CU.Font.callout).foregroundStyle(CU.textSecondary)
            }
            HStack(spacing: CU.Space.s) {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(CapsuleButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Save") {
                    if let tags = draft.result() { save(tags); dismiss() }
                }
                .buttonStyle(CapsuleButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(CU.Space.l)
        .frame(width: 400)
        .background(CU.bgPanel)
        .foregroundStyle(CU.text)
        .onAppear { fieldFocused = true }
    }
}

/// The tags so far, wrapping onto lines, each with a remove button.
private struct FlowTags: View {
    let tags: [String]
    let remove: (String) -> Void

    var body: some View {
        if tags.isEmpty {
            Text("No tags yet.").cuRole(CU.Font.callout).foregroundStyle(CU.textSecondary)
        } else {
            WrapLayout(spacing: 6) {
                ForEach(tags, id: \.self) { tag in
                    HStack(spacing: 4) {
                        Text(tag).cuRole(CU.Font.callout).foregroundStyle(CU.text).lineLimit(1)
                        Button { remove(tag) } label: {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(CU.textSecondary).frame(width: 14, height: 14)
                        }
                        .buttonStyle(.plain).accessibilityLabel("Remove tag \(tag)")
                    }
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(CU.bgFill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }
        }
    }
}

/// A minimal left-to-right layout that wraps to the next line.
private struct WrapLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(in: proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let laid = arrange(in: bounds.width, subviews)
        for (subview, origin) in zip(subviews, laid.origins) {
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(in width: CGFloat, _ subviews: Subviews) -> (origins: [CGPoint], size: CGSize) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return (origins, CGSize(width: maxX, height: y + rowHeight))
    }
}

/// The word LIVE on a white pill (mockup `.livep`): used on the On Air panel and the player bar. A word, never a colour alone.
struct LiveBadge: View {
    var text = "LIVE"

    var body: some View {
        Text(text).font(CU.Font.caption.weighted(.bold)).tracking(0.8)
            .foregroundStyle(CU.accentStrong)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(CU.onMedia, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .accessibilityLabel(text.capitalized)
    }
}

/// The dark ground of a station that plays, on the On Air panel and the player bar (mockup `.hero` and `.pb`): the accent pulled
/// towards black. White text on it keeps its contrast at every hue, in Day and in Night.
enum LiveStationPlate {
    static var gradient: LinearGradient {
        LinearGradient(colors: [CU.accentStrong.mix(with: CU.shadowInk, by: 0.55), CU.shadowInk.opacity(0.92)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
