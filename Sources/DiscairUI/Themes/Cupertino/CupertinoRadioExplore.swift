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
    @FocusState private var focusedStation: String?
    @FocusState private var searching: Bool

    private func filter<T>(_ key: WritableKeyPath<RadioExploreModel.Filters, T>, _ value: T) {
        var filters = model.filters
        filters[keyPath: key] = value
        model.setFilters(filters)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CU.Space.m) {
            ViewThatFits(in: .horizontal) {
                HStack { search; controls }
                VStack(alignment: .leading) { search; FlowLayout(spacing: 6) { controls } }
            }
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

    private var search: some View {
        HStack {
            Image(systemName: "magnifyingglass")
            TextField("Search stations, genres, countries, or languages…", text: Binding(
                get: { model.filters.query }, set: { filter(\.query, $0) }))
                .textFieldStyle(.plain).focused($searching)
        }
        .padding(8).background(CU.bgFill, in: Capsule())
        .overlay(Capsule().stroke(searching ? CU.accent : .clear))
        .frame(minWidth: 180)
    }

    @ViewBuilder private var controls: some View {
        let f = model.filters
        menu(model.facets?.countries.first { $0.countryCode == f.countryCode }?.name ?? "Country") {
            Button("All countries") { filter(\.countryCode, nil) }
            ForEach(model.facets?.countries ?? [], id: \.name) { c in
                Button(Self.flag(c.countryCode) + " " + c.name) { filter(\.countryCode, c.countryCode) }
            }
        }
        menu(f.tag?.capitalized ?? "Genre") {
            Button("All genres") { filter(\.tag, nil) }
            ForEach(model.facets?.genres ?? [], id: \.name) { g in Button(g.name) { filter(\.tag, g.name.lowercased()) } }
        }
        menu(f.bitrateMin == 0 ? "Any quality" : "≥ \(f.bitrateMin) kbps") {
            ForEach([0, 128, 192], id: \.self) { n in Button(n == 0 ? "Any quality" : "≥ \(n) kbps") { filter(\.bitrateMin, n) } }
        }
        let sorts: [(RadioExploreSort, String)] = [(.trend,"Trending"), (.votes,"Top Voted"), (.bitrate,"Bitrate"), (.name,"A–Z")]
        menu(sorts.first { $0.0 == f.sort }?.1 ?? "Sort") {
            ForEach(sorts, id: \.0.rawValue) { sort, label in Button(label) { filter(\.sort, sort) } }
        }
        Button("Relay-ready") { filter(\.relayReady, !f.relayReady) }
            .buttonStyle(.plain).padding(6).foregroundStyle(f.relayReady ? CU.content : CU.textSecondary)
            .background(f.relayReady ? CU.text : CU.bgFill, in: Capsule())
        if f.active { Button("Clear") { model.setFilters(.init()) }.buttonStyle(CapsuleButtonStyle(small: true)) }
    }

    private func menu<Choices: View>(_ label: String, @ViewBuilder choices: () -> Choices) -> some View {
        Menu(label, content: choices).menuStyle(.borderlessButton).fixedSize()
            .padding(6).background(CU.bgFill, in: Capsule())
    }

    private func heading(_ label: String) -> some View {
        Text(label.uppercased()).cuRole(CU.Font.eyebrow).foregroundStyle(CU.textSecondary)
    }

    private var directory: some View {
        LazyVStack(alignment: .leading, spacing: CU.Space.m) {
            if model.filters.active {
                HStack {
                    Button("← Browse Hub") { model.setFilters(.init()) }.buttonStyle(CapsuleButtonStyle(small: true))
                    heading("\(model.items.count) stations")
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
                heading("Browse by Genre")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3)) {
                    ForEach(Array(hub.genres.enumerated()), id: \.element.name) { index, genre in
                        Button { filter(\.tag, genre.name.lowercased()) } label: {
                            VStack(alignment: .leading) {
                                Text(genre.name).cuRole(CU.Font.title3)
                                Text("\(genre.stationCount) stations").cuRole(CU.Font.caption)
                            }.padding(.horizontal).frame(maxWidth: .infinity, alignment: .leading).frame(height: 64)
                            .foregroundStyle(CU.onMedia).background(CU.genreColors[index % CU.genreColors.count].gradient,
                                                                   in: RoundedRectangle(cornerRadius: 12))
                        }.buttonStyle(.plain)
                    }
                }
                heading("Browse by Country")
                FlowLayout(spacing: 6) {
                    ForEach(hub.countries, id: \.name) { c in
                        Button("\(Self.flag(c.countryCode)) \(c.name) · \(c.stationCount)") { filter(\.countryCode, c.countryCode) }
                            .buttonStyle(CapsuleButtonStyle(small: true))
                    }
                }
                shelf("Trending Worldwide", hub.trending)
                shelf("High Bitrate (≥ 192 kbps)", hub.highBitrate)
            } else if model.hubPhase == .failed { failure { model.loadHub() } }
            else if model.hubPhase == .loading { ProgressView("Loading radio directory…") }
            else { Text("Connect to Librarian to explore stations.") }
        }
    }

    private func failure(_ retry: @escaping () -> Void) -> some View {
        VStack(alignment: .leading) {
            Label("Could not reach Radio Browser.", systemImage: "exclamationmark.triangle").foregroundStyle(CU.danger)
            Button("Try again", action: retry).buttonStyle(CapsuleButtonStyle(small: true))
        }
    }

    private func shelf(_ title: String, _ stations: [RadioExploreStation]) -> some View {
        VStack(alignment: .leading) {
            heading(title)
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
                        Button("#" + tag) { filter(\.tag, tag) }.buttonStyle(CapsuleButtonStyle(small: true))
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
