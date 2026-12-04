import DiscairLibrarian
import SwiftUI

extension CU {
    static let genreColors = [0x4239AA, 0x096861, 0x9A3412, 0x165889, 0x69339B, 0x98163B].map { CURGB(UInt32($0)).color }
}

struct CupertinoRadioExplore: View {
    let player: PlayerModel
    let model: RadioExploreModel
    let librarian: LibrarianClient?
    let wide: Bool
    @State private var relay = true
    @State private var autoTag = true
    @State private var genresExpanded = false
    @FocusState private var focusedStation: String?
    @FocusState private var searching: Bool

    private static let genreCardWidth: CGFloat = 150
    private static let genreCardHeight: CGFloat = 84
    private static let previewGenreCount = 4

    private func filterBinding<Value>(_ keyPath: WritableKeyPath<RadioExploreModel.Filters, Value>) -> Binding<Value> {
        Binding(get: { model.filters[keyPath: keyPath] }, set: { model.updateFilter(keyPath, to: $0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CU.Space.m) {
            searchBar
            if wide {
                HStack(alignment: .top, spacing: CU.Space.l) {
                    ScrollViewReader { proxy in
                        ScrollView { directory }
                            .onChange(of: model.selection?.stationUUID) { _, id in
                                if model.filters.active, let id { proxy.scrollTo(id) }
                            }
                    }
                    ScrollView { inspector }.frame(width: CupertinoStations.panelWidth)
                }
            } else {
                ScrollView { VStack(alignment: .leading) { directory; inspector } }
            }
        }
        .foregroundStyle(CU.text)
        .task {
            if model.hub == nil { model.loadHub() }
            if model.filters.active && model.resultsPhase == .idle { model.loadResults() }
        }
        .onDisappear { model.cancelReads() }
        .onChange(of: model.selection?.stationUUID) { relay = true; autoTag = true }
    }

    private var searchBar: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: CU.Space.m) { searchField.frame(minWidth: 200); inlineFilters }
            VStack(alignment: .trailing, spacing: CU.Space.s) { searchField; inlineFilters }
        }
        .font(CU.Font.body.font)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity)
        .background(CU.bgFill, in: shape)
        .overlay { shape.strokeBorder(searching ? CU.textSecondary : .clear).allowsHitTesting(false) }
    }

    private var searchField: some View {
        HStack(spacing: CU.Space.s) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(CU.textSecondary)
                .accessibilityHidden(true)
            TextField("Search radio stations", text: filterBinding(\.query),
                      prompt: Text("Search stations, genres, countries, languages…").foregroundStyle(CU.textSecondary))
                .textFieldStyle(.plain)
                .focused($searching)
                .accessibilityLabel("Search radio stations")
        }
        .frame(maxWidth: .infinity)
    }

    private var inlineFilters: some View {
        HStack(spacing: CU.Space.s) {
            countryMenu
            filterSeparator
            qualityMenu
            filterSeparator
            relayFilter
        }
        .fixedSize()
    }

    private var filterSeparator: some View {
        Text("·").foregroundStyle(CU.textSecondary).accessibilityHidden(true)
    }

    private var countryMenu: some View {
        let code = model.filters.countryCode
        let country = code.map { code in
            let name = model.facets?.countries.first { $0.countryCode == code }?.name ?? code
            return RadioExploreModel.countryDisplayName(name, code: code)
        }
        return menu(country ?? "Country", name: "Country", value: country ?? "All countries", active: code != nil) {
            Picker("Country", selection: filterBinding(\.countryCode)) {
                Text("All countries").tag(String?.none)
                ForEach(model.facets?.countries ?? [], id: \.countryCode) { country in
                    if let code = country.countryCode, !code.isEmpty {
                        Text(countryLabel(country)).tag(Optional(code))
                    }
                }
            }
            .pickerStyle(.inline)
        }
        .help(country ?? "Filter by country")
    }

    private func countryLabel(_ country: RadioExploreFacet) -> String {
        "\(Self.flag(country.countryCode)) \(countryName(country))"
    }

    private func countryName(_ country: RadioExploreFacet) -> String {
        RadioExploreModel.countryDisplayName(country.name, code: country.countryCode)
    }

    private var qualityMenu: some View {
        let minimum = model.filters.bitrateMin
        let quality = minimum == 0 ? "Any quality" : "≥ \(minimum) kbps"
        return menu(minimum == 0 ? "Quality" : quality, name: "Quality", value: quality, active: minimum != 0) {
            Picker("Quality", selection: filterBinding(\.bitrateMin)) {
                Text("Any quality").tag(0)
                Text("≥ 128 kbps").tag(128)
                Text("≥ 192 kbps").tag(192)
            }
            .pickerStyle(.inline)
        }
    }

    private var relayFilter: some View {
        let enabled = model.filters.relayReady
        return Button { model.updateFilter(\.relayReady, to: !enabled) } label: {
            HStack(spacing: CU.Space.xs) {
                Image(systemName: "checkmark").opacity(enabled ? 1 : 0).accessibilityHidden(true)
                Text("Relay-ready")
            }
            .foregroundStyle(enabled ? CU.text : CU.textSecondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Relay-ready only")
        .accessibilityValue(enabled ? "On" : "Off")
    }

    private var sortMenu: some View {
        let sorts: [(RadioExploreSort, String)] = [(.trend, "Trending"), (.votes, "Top Voted"), (.bitrate, "Bitrate"), (.name, "A–Z")]
        let sort = model.filters.sort
        let label = sorts.first { $0.0 == sort }?.1 ?? "Trending"
        return menu(sort == .trend ? "Sort" : label, name: "Sort stations", value: label, active: sort != .trend) {
            Picker("Sort stations", selection: filterBinding(\.sort)) {
                ForEach(sorts, id: \.0.rawValue) { sort, label in Text(label).tag(sort) }
            }
            .pickerStyle(.inline)
        }
    }

    private func menu<Choices: View>(_ label: String, name: String, value: String, active: Bool,
                                    @ViewBuilder choices: () -> Choices) -> some View {
        Menu(content: choices) {
            HStack(spacing: CU.Space.xs) {
                Text(label).lineLimit(1).frame(maxWidth: 132)
                Image(systemName: "chevron.down").font(CU.Icon.small(.semibold))
            }
            .foregroundStyle(active ? CU.text : CU.textSecondary)
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(name)
        .accessibilityValue(value)
    }

    private func heading(_ label: String) -> some View {
        Text(label.uppercased()).cuRole(CU.Font.eyebrow).foregroundStyle(CU.textSecondary)
    }

    private var directory: some View {
        LazyVStack(alignment: .leading, spacing: CU.Space.m) {
            if model.filters.active {
                HStack {
                    Button("← Browse Hub") { model.setFilters(.init()) }.buttonStyle(CapsuleButtonStyle(small: true))
                    heading(model.items.count == 1 ? "1 station" : "\(model.items.count) stations")
                    Spacer(minLength: 0)
                    sortMenu
                }
                ForEach(model.items, id: \.stationUUID) { station in card(station, row: true); Divider() }
                if model.resultsPhase == .failed {
                    failure { model.loadResults() }
                } else if model.resultsPhase == .loading { ProgressView("Loading radio directory…") }
                else {
                    if model.items.isEmpty { Text("No stations match these filters.") }
                    if model.hasMore { Button("Load more") { model.loadResults() }.buttonStyle(CapsuleButtonStyle(outlined: true)) }
                }
            } else if let hub = model.hub {
                if !hub.genres.isEmpty { genres(hub.genres) }
                let countries = (model.facets?.countries ?? hub.countries).filter { !($0.countryCode ?? "").isEmpty }
                if !countries.isEmpty { countriesSection(hub.countries, all: countries) }
                shelf("Trending Worldwide", hub.trending, showsSort: true)
                shelf("High Bitrate (≥ 192 kbps)", hub.highBitrate)
            } else if model.hubPhase == .failed { failure { model.loadHub() } }
            else if model.hubPhase == .loading { ProgressView("Loading radio directory…") }
            else { Text("Connect to Librarian to explore stations.") }
        }
    }

    private func genres(_ genres: [RadioExploreFacet]) -> some View {
        let hasMore = genres.count > Self.previewGenreCount
        return VStack(alignment: .leading, spacing: CU.Space.s) {
            RadioSectionLabel("Genres")
            if genresExpanded && hasMore {
                let columns = [GridItem(.adaptive(minimum: Self.genreCardWidth, maximum: Self.genreCardWidth),
                                        spacing: CU.Space.s)]
                LazyVGrid(columns: columns, alignment: .leading, spacing: CU.Space.s) {
                    genreCards(genres)
                    genreDisclosure(expanded: true)
                }
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: CU.Space.s) {
                        genreCards(Array(genres.prefix(Self.previewGenreCount)))
                        if hasMore { genreDisclosure(expanded: false) }
                    }
                }
            }
        }
    }

    private func genreCards(_ genres: [RadioExploreFacet]) -> some View {
        ForEach(Array(genres.enumerated()), id: \.element.name) { index, genre in
            Button { model.updateFilter(\.tag, to: genre.name.lowercased()) } label: {
                genreTile(fill: CU.genreColors[index % CU.genreColors.count].gradient) {
                    VStack(alignment: .leading, spacing: CU.Space.xs) {
                        Text(genre.name).font(CU.Font.body.weighted(.bold)).lineLimit(1)
                        Text(genre.stationCount.formatted()).cuRole(CU.Font.caption).foregroundStyle(CU.onMedia.opacity(0.85))
                    }
                    .foregroundStyle(CU.onMedia)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(genre.name)
            .accessibilityValue(stationCount(genre))
        }
    }

    private func genreDisclosure(expanded: Bool) -> some View {
        Button { genresExpanded = !expanded } label: {
            genreTile(fill: CU.bgFill) {
                HStack(spacing: CU.Space.xs) {
                    Text(expanded ? "Show fewer" : "More").font(CU.Font.body.weighted(.bold))
                    Image(systemName: expanded ? "chevron.up" : "chevron.right").font(CU.Icon.small(.semibold))
                }
                .foregroundStyle(CU.text)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(expanded ? "Show fewer genres" : "More genres")
    }

    private func genreTile<Fill: ShapeStyle, Content: View>(fill: Fill, @ViewBuilder content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        return content()
            .padding(12)
            .frame(width: Self.genreCardWidth, height: Self.genreCardHeight, alignment: .bottomLeading)
            .background(fill, in: shape)
            .contentShape(shape)
    }

    private func countriesSection(_ featured: [RadioExploreFacet], all countries: [RadioExploreFacet]) -> some View {
        VStack(alignment: .leading, spacing: CU.Space.s) {
            RadioSectionLabel("Countries")
            FlowLayout(spacing: 6) {
                ForEach(Array(featured.filter { !($0.countryCode ?? "").isEmpty }.prefix(6)), id: \.countryCode) { country in
                    Button { model.updateFilter(\.countryCode, to: country.countryCode) } label: {
                        RadioQuietChip { Text(countryLabel(country)) }
                    }
                    .buttonStyle(.plain)
                    .help(stationCount(country))
                    .accessibilityLabel(countryName(country))
                    .accessibilityValue(stationCount(country))
                }
                Menu {
                    ForEach(countries, id: \.countryCode) { country in
                        Button(countryLabel(country)) { model.updateFilter(\.countryCode, to: country.countryCode) }
                            .accessibilityLabel(countryName(country))
                    }
                } label: {
                    RadioQuietChip {
                        HStack(spacing: CU.Space.xs) {
                            Text("All countries")
                            Image(systemName: "chevron.right").font(CU.Icon.small(.semibold))
                        }
                    }
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .accessibilityLabel("All countries")
            }
        }
    }

    private func stationCount(_ facet: RadioExploreFacet) -> String {
        facet.stationCount == 1 ? "1 station" : "\(facet.stationCount.formatted()) stations"
    }

    private func failure(_ retry: @escaping () -> Void) -> some View {
        VStack(alignment: .leading) {
            Label("Could not reach Radio Browser.", systemImage: "exclamationmark.triangle").foregroundStyle(CU.danger)
            Button("Try again", action: retry).buttonStyle(CapsuleButtonStyle(small: true))
        }
    }

    private func shelf(_ title: String, _ stations: [RadioExploreStation], showsSort: Bool = false) -> some View {
        VStack(alignment: .leading) {
            HStack {
                heading(title)
                if showsSort { Spacer(minLength: 0); sortMenu }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 2)) {
                ForEach(stations, id: \.stationUUID) { card($0, row: false) }
            }
        }
    }

    private func card(_ s: RadioExploreStation, row: Bool) -> some View {
        let selected = model.selection?.stationUUID == s.stationUUID
        let shape = RoundedRectangle(cornerRadius: row ? 10 : 14)
        return VStack(alignment: .leading) {
            HStack {
                Button { model.select(s) } label: {
                    HStack {
                        ExploreLogo(station: s, librarian: librarian, size: row ? 36 : 40)
                        VStack(alignment: .leading) {
                            HStack {
                                Text(s.name).cuRole(CU.Font.headline)
                                if isAuditioning(s) { LiveBadge(text: row ? "PREVIEW" : "LIVE") }
                            }
                            Text(country(s) + (row ? "" : " · " + stream(s))).cuRole(CU.Font.caption)
                            if row { Text(s.tags.prefix(2).joined(separator: " · ")).cuRole(CU.Font.caption) }
                        }.lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .onKeyPress(keys: [.upArrow, .downArrow]) { key in
                    guard row, let index = model.items.firstIndex(of: s) else { return .ignored }
                    let next = index + (key.key == .downArrow ? 1 : -1)
                    if model.items.indices.contains(next) { model.select(model.items[next]); focusedStation = model.items[next].stationUUID }
                    return .handled
                }
                .onKeyPress(.return) {
                    guard row, librarian != nil else { return .ignored }
                    audition(s)
                    return .handled
                }
                .focused($focusedStation, equals: s.stationUUID)
                if row {
                    VStack(alignment: .trailing) { Text(stream(s)).cuRole(CU.Font.caption); Text(relayStatus(s)).cuRole(CU.Font.caption) }
                    actions(s, compact: true)
                }
            }
            if !row {
                HStack {
                    Text(s.tags.prefix(2).joined(separator: " · ")).cuRole(CU.Font.caption)
                        .foregroundStyle(CU.textSecondary).lineLimit(1)
                    Spacer(minLength: 0)
                    actions(s, compact: true)
                }
            }
        }.padding(10).background(selected ? CU.accentTint : row ? CU.content : CU.bgPanel, in: shape)
        .overlay(shape.stroke(selected && !row ? CU.accent : .clear, lineWidth: 1.5).allowsHitTesting(false))
    }

    static func flag(_ code: String?) -> String {
        guard let code, code.utf8.count == 2, code.utf8.allSatisfy({ (65...90).contains($0) }) else { return "" }
        return code.unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }.map(String.init).joined()
    }
    private func country(_ s: RadioExploreStation) -> String { [Self.flag(s.countryCode), s.country].compactMap { $0 }.joined(separator: " ") }
    private func stream(_ s: RadioExploreStation) -> String { [s.codec, s.bitrate > 0 ? "\(s.bitrate) kbps" : nil].compactMap { $0 }.joined(separator: " · ") }
    private func relayStatus(_ s: RadioExploreStation) -> String { s.hls ? "HLS" : s.relayReady ? "Relay-ready" : "Direct only" }

    private func isAuditioning(_ station: RadioExploreStation) -> Bool {
        player.preview?.station.stationUUID == station.stationUUID && player.preview?.phase != .unreachable
    }

    private func audition(_ station: RadioExploreStation) {
        guard let librarian else { return }
        model.select(station)
        player.togglePreview(station, librarian: librarian)
    }

    @ViewBuilder private func actions(_ s: RadioExploreStation, compact: Bool) -> some View {
        let active = isAuditioning(s)
        let title = active ? "Stop Preview" : "Audition"
        let icon = active ? "stop.fill" : "play.fill"
        Button { audition(s) } label: {
            if compact { Image(systemName: icon) } else { Label(title, systemImage: icon) }
        }
        .buttonStyle(CapsuleButtonStyle(small: compact))
        .disabled(librarian == nil)
        .accessibilityLabel(title)
        let added = model.alreadyAdded(s)
        if added {
            Text("✓ Added").capsulePill(size: compact ? .small : .regular, foreground: CU.success, fill: CU.successTint)
        } else {
            Button(compact ? "+ Add" : "+ Add Station") {
                Task { await model.add(s, enableRelay: compact || relay, autoTag: compact || autoTag) }
            }.buttonStyle(CapsuleButtonStyle(primary: true, small: compact))
        }
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: CU.Space.m) {
            HStack { heading("Station Details"); Spacer(); if model.selection != nil { Text("● Online").foregroundStyle(CU.success) } }
            if let s = model.selection {
                HStack {
                    ExploreLogo(station: s, librarian: librarian, size: 56)
                    VStack(alignment: .leading) {
                        Text(s.name).cuRole(CU.Font.title3)
                        Text([country(s), s.language].compactMap { $0 }.joined(separator: " · ")).cuRole(CU.Font.callout)
                    }
                }
                FlowLayout(spacing: 5) {
                    ForEach(s.tags, id: \.self) { tag in
                        Button("#" + tag) { model.updateFilter(\.tag, to: tag) }.buttonStyle(CapsuleButtonStyle(small: true))
                    }
                }
                Divider()
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 2), alignment: .leading) {
                    VStack(alignment: .leading) { heading("Stream"); Text(stream(s)) }
                    VStack(alignment: .leading) { heading("Community"); Text("▲ \(s.votes) (\(s.clickTrend.formatted(.number.sign(strategy: .always()))))") }
                    VStack(alignment: .leading) { heading("Relay"); Text(s.relayReady ? "Compatible" : s.hls ? "HLS (direct only)" : "Direct only").foregroundStyle(s.relayReady ? CU.success : CU.textSecondary) }
                    VStack(alignment: .leading) {
                        heading("Homepage")
                        if let raw = s.homepageURL, let url = URL(string: raw), ["https","http"].contains(url.scheme?.lowercased() ?? ""), let host = url.host {
                            Link(host, destination: url).lineLimit(1)
                        } else { Text("Unavailable") }
                    }
                }
                Divider()
                Toggle("Enable Librarian relay", isOn: s.hls ? .constant(false) : $relay).disabled(s.hls)
                Text(s.hls ? "HLS streams support direct playback only." : "Song titles & Download when supported").cuRole(CU.Font.caption)
                if let tag = s.tags.first { Toggle("Auto-tag as #" + tag, isOn: $autoTag) }
                HStack { actions(s, compact: false) }
            } else { Text("Select a station to see its details.") }
            if let note = model.actionNote { Text(note).cuRole(CU.Font.callout) }
        }.padding(CU.Space.m).background(CU.bgPanel, in: RoundedRectangle(cornerRadius: 24))
    }
}

struct ExploreLogo: View {
    let station: RadioExploreStation
    let librarian: LibrarianClient?
    let size: CGFloat
    @State private var image: NSImage?
    var body: some View {
        ZStack {
            CU.bgFillOnPanel
            if let image { Image(nsImage: image).resizable().scaledToFill() }
            else { Text(station.name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()).bold() }
        }.frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.22))
        .task(id: station.stationUUID) {
            image = nil
            if let payload = try? await librarian?.radioExploreLogo(stationUUID: station.stationUUID), !Task.isCancelled {
                image = NSImage(data: payload.data)
            }
        }
    }
}
