import DiscairLibrarian
import SwiftUI

/// Discover: the Librarian's lists in the order it gives them (For you, Classics, New releases, Saved). No mockup
/// exists; it follows Cupertino's rules. Every row keeps Get, Save and Not for me as text buttons.
struct CupertinoDiscover: View {
    let state: AppState
    private var model: DiscoveryModel { state.discovery }

    var body: some View {
        if let id = state.playlistInbox.editionID,
           state.session == nil || state.session?.librarian != nil {
            CupertinoInboxEdition(state: state, id: id)
        } else {
            browse
        }
    }

    private var browse: some View {
        let request = model.selected == .newReleases ? model.freshRequest : nil
        let legacyKind = request == nil ? model.selected : nil
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Discover").font(CU.title(34)).padding(.top, 4).accessibilityAddTraits(.isHeader)
                CupertinoInboxShelf(state: state)
                CupertinoMixShelf(state: state)
                HStack(spacing: 8) {
                    ForEach(DiscoveryModel.Kind.allCases) { k in
                        let on = model.selected == k
                        Button(k.title) { model.selected = k }
                            .buttonStyle(CapsuleButtonStyle(primary: on, small: true))
                            .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                if model.selected == .newReleases { releaseControls }
                if let request {
                    freshContent(request)
                } else {
                    content
                }
            }
            .padding(.horizontal, CU.Space.xl)
        }
        .scrollEdgeEffectStyle(.hard, for: .top)
        .task(id: request) {
            if let request { await model.loadFreshReleases(request) }
        }
        .task(id: [legacyKind?.rawValue ?? "", model.connectionRevision.uuidString]) {
            if let legacyKind { Task { await model.load(legacyKind) } }
        }
    }

    private var releaseControls: some View {
        @Bindable var model = model
        return HStack(spacing: 12) {
            Picker("Release feed", selection: $model.freshView) {
                Text("MusicBrainz").tag(nil as FreshReleaseView?)
                Text("Personal").tag(FreshReleaseView.personal)
                Text("Upcoming").tag(FreshReleaseView.upcoming)
            }
            .pickerStyle(.segmented)
            .fixedSize()
            if model.freshView != nil {
                Picker("Release type", selection: $model.freshType) {
                    Text("All types").tag(nil as FreshReleaseType?)
                    ForEach(FreshReleaseType.allCases, id: \.self) { type in
                        Text(type.rawValue).tag(type)
                    }
                }
                .fixedSize()
                Button("Reload", systemImage: "arrow.clockwise") { model.reloadFreshReleases() }
                    .labelStyle(.iconOnly)
                    .help("Reload Fresh Releases")
            }
        }
    }

    @ViewBuilder private func freshContent(_ request: DiscoveryModel.FreshRequest) -> some View {
        switch model.freshPage {
        case .loading:
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Loading releases…") }
                .foregroundStyle(CU.textSecondary)
        case .failed(let message):
            freshUnavailable(message, retry: true)
        case .loaded(let releases):
            switch releases.state {
            case .unconfigured:
                freshUnavailable("Connect ListenBrainz in Settings to see these releases.", retry: false)
            case .unavailable:
                freshUnavailable("ListenBrainz releases are temporarily unavailable.", retry: true)
            case .empty:
                Text(request.view == .upcoming ? "No upcoming releases found." : "No personal releases found.")
                    .foregroundStyle(CU.textSecondary)
            case .ready:
                if releases.totalCount > releases.items.count {
                    Text("Showing \(releases.items.count) of \(releases.totalCount) releases").foregroundStyle(CU.textSecondary)
                }
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(releases.items) { release in freshRow(release) }
                }
            }
        }
    }

    private func freshUnavailable(_ message: String, retry: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message).foregroundStyle(CU.textSecondary)
            HStack(spacing: 8) {
                Button("Show MusicBrainz") { model.freshView = nil }
                    .buttonStyle(CapsuleButtonStyle(small: true))
                if retry {
                    Button("Try again") { model.reloadFreshReleases() }
                        .buttonStyle(CapsuleButtonStyle(small: true))
                }
            }
        }
    }

    private func freshRow(_ release: FreshRelease) -> some View {
        let album = DiscoveryModel.album(for: release)
        return Button { state.open(album: album) } label: {
            HStack(spacing: 16) {
                CoverView(album: album).frame(width: 64).clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 4) {
                    Text(release.album).font(CU.Font.title3.weighted(.semibold)).lineLimit(1)
                    Text(release.artist).lineLimit(1).foregroundStyle(CU.textSecondary)
                    let labels = release.upcoming && release.owned == true ? "\(release.label) · Upcoming" : release.label
                    Text("\(release.primaryType.rawValue) · \(labels) · \(release.releaseDate)")
                        .foregroundStyle(CU.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(CU.bgPanel, in: RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens album details")
    }

    @ViewBuilder private var content: some View {
        let k = model.selected
        let p = model.page(k)
        let albums = state.visible(p.albums)
        switch p.phase {
        case .idle, .loading:
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Loading \(k.title)…") }.foregroundStyle(CU.textSecondary).padding(.top, 8)
        case .failed(let m):
            VStack(alignment: .leading, spacing: 8) {
                Text(m).foregroundStyle(CU.textSecondary)
                Button("Try again") { Task { await model.load(k, force: true) } }.buttonStyle(CapsuleButtonStyle(primary: true, small: true))
            }.padding(.top, 8)
        case .loaded:
            if albums.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(p.message ?? "Nothing here.").foregroundStyle(CU.textSecondary)
                    if k != .saved {
                        Button(p.building ? "Building…" : "Build this list") { Task { await model.build(k) } }
                            .buttonStyle(CapsuleButtonStyle(small: true)).disabled(p.building)
                    }
                }.padding(.top, 8)
            }
            ForEach(albums) { a in row(a, kind: k) }
        }
    }

    private func row(_ a: AlbumItem, kind: DiscoveryModel.Kind) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Button { state.open(album: a) } label: {
                CoverView(album: a).frame(width: 84).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .shadow(color: CU.shadowInk.opacity(0.15), radius: 5, y: 3)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Open \(a.title)")
            VStack(alignment: .leading, spacing: 4) {
                Button { state.open(album: a) } label: { Text(a.title).font(CU.Font.title3.weighted(.semibold)).lineLimit(1).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Open \(a.title)")
                Button(a.artist) { state.openArtist(named: a.artist) }.buttonStyle(.plain).foregroundStyle(CU.textSecondary)
                if let line = a.reasonLine { Text(line).font(CU.Font.callout.weighted(.semibold)).lineLimit(2) }
                if let r = a.reason { Text(r).font(CU.Font.callout.weighted(.regular)).foregroundStyle(CU.textSecondary).lineLimit(2) }
                if !a.suggestedTracks.isEmpty {
                    Text("Try: " + a.suggestedTracks.prefix(3).joined(separator: ", ")).font(CU.Font.callout.weighted(.regular)).foregroundStyle(CU.textSecondary).lineLimit(1)
                }
                DiscoverPeek(album: a, hovered: state.discovery.hoveredAlbum == a.id)
                HStack(spacing: 8) {
                    Button(state.acquisition.buttonLabel(for: a)) { state.actions.get(album: a) }
                        .buttonStyle(CapsuleButtonStyle(small: true)).disabled(!state.acquisition.canGet(a))
                        .help(state.acquisition.detail(for: a)).accessibilityHint(state.acquisition.detail(for: a))
                    Button(state.acquisition.isSaved(a) ? "Saved" : "Save") { state.actions.save(album: a) }
                        .buttonStyle(CapsuleButtonStyle(small: true)).disabled(state.acquisition.isSaved(a))
                    Button("Not for me") { state.actions.notForMe(album: a) }.buttonStyle(CapsuleButtonStyle(small: true, outlined: true))
                    // Saved rows are bookmarks: no Not for me on the web's Saved page, so no artist or genre feedback here either.
                    if kind != .saved { CupertinoPickFeedbackMenu(state: state, album: a) }
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(CU.bgPanel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onHover { on in
            let model = state.discovery
            if on { model.hoveredAlbum = a.id } else if model.hoveredAlbum == a.id { model.hoveredAlbum = nil }
        }
        .accessibilityElement(children: .contain)
    }
}
