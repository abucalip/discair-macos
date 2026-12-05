import DiscairLibrarian
import SwiftUI

/// Discover: the Librarian's lists in the order it gives them (For you, Classics, New releases, Saved). No mockup
/// exists; it follows Cupertino's rules. Every row keeps Get, Save and Not for me as text buttons.
struct CupertinoDiscover: View {
    let state: AppState
    private var model: DiscoveryModel { state.discovery }

    var body: some View {
        let request = model.selected == .newReleases ? model.freshRequest : nil
        let legacyKind = request == nil && model.selected != .coverColor ? model.selected : nil
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Discover").font(CU.title(34)).padding(.top, 4).accessibilityAddTraits(.isHeader)
                HStack(spacing: 8) {
                    ForEach(DiscoveryModel.Kind.allCases) { k in
                        let on = model.selected == k
                        Button(k.title) { model.selected = k }
                            .buttonStyle(CapsuleButtonStyle(primary: on, small: true))
                            .focusedValue(\.consumesSpaceKey, k == .coverColor)
                            .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                if model.selected == .newReleases { releaseControls }
                if model.selected == .coverColor {
                    CupertinoCoverColor(state: state)
                } else if let request {
                    freshContent(request)
                } else {
                    content
                }
            }
            .padding(.horizontal, CU.Space.xl)
            .pageBottomClearance()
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
            CUSegmented([(nil, "MusicBrainz"), (.personal, "Personal"), (.upcoming, "Upcoming")],
                        selection: $model.freshView, accessibilityName: "Release feed")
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
            LazyVStack(alignment: .leading, spacing: 16) {
                ForEach(albums) { a in DiscoverAlbumRow(state: state, album: a, kind: k) }
            }
        }
    }
}

/// Isolated row view so hover state only updates the hovered row while scrolling instead of re-evaluating the whole list.
private struct DiscoverAlbumRow: View {
    let state: AppState
    let album: AlbumItem
    let kind: DiscoveryModel.Kind
    @State private var hovered = false

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Button { state.open(album: album) } label: {
                CoverView(album: album).frame(width: 84).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .shadow(color: CU.shadowInk.opacity(0.15), radius: 5, y: 3)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Open \(album.title)")
            VStack(alignment: .leading, spacing: 4) {
                Button { state.open(album: album) } label: { Text(album.title).font(CU.Font.title3.weighted(.semibold)).lineLimit(1).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Open \(album.title)")
                Button(album.artist) { state.openArtist(named: album.artist) }.buttonStyle(.plain).foregroundStyle(CU.textSecondary)
                if let line = album.reasonLine { Text(line).font(CU.Font.callout.weighted(.semibold)).lineLimit(2) }
                if let r = album.reason { Text(r).font(CU.Font.callout.weighted(.regular)).foregroundStyle(CU.textSecondary).lineLimit(2) }
                if !album.suggestedTracks.isEmpty {
                    Text("Try: " + album.suggestedTracks.prefix(3).joined(separator: ", ")).font(CU.Font.callout.weighted(.regular)).foregroundStyle(CU.textSecondary).lineLimit(1)
                }
                DiscoverPeek(album: album, hovered: hovered)
                HStack(spacing: 8) {
                    Button(state.acquisition.buttonLabel(for: album)) { state.actions.get(album: album) }
                        .buttonStyle(CapsuleButtonStyle(small: true)).disabled(!state.acquisition.canGet(album))
                        .help(state.acquisition.detail(for: album)).accessibilityHint(state.acquisition.detail(for: album))
                    Button(state.acquisition.isSaved(album) ? "Saved" : "Save") { state.actions.save(album: album) }
                        .buttonStyle(CapsuleButtonStyle(small: true)).disabled(state.acquisition.isSaved(album))
                    Button("Not for me") { state.actions.notForMe(album: album) }.buttonStyle(CapsuleButtonStyle(small: true, outlined: true))
                    // Saved rows are bookmarks: no Not for me on the web's Saved page, so no artist or genre feedback here either.
                    if kind != .saved { CupertinoPickFeedbackMenu(state: state, album: album) }
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(CU.bgPanel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onHover { hovered = $0 }
        .accessibilityElement(children: .contain)
    }
}
