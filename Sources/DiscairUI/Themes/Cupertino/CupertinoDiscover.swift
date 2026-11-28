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
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Discover").font(CU.title(34)).padding(.top, 4).accessibilityAddTraits(.isHeader)
                CupertinoInboxShelf(state: state)
                CupertinoMixShelf(state: state)
                HStack(spacing: 8) {
                    ForEach(DiscoveryModel.Kind.allCases) { k in
                        let on = model.selected == k
                        Button(k.title) { model.selected = k; Task { await model.load(k) } }
                            .buttonStyle(CapsuleButtonStyle(primary: on, small: true))
                            .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                content
            }
            .padding(.horizontal, CU.Space.xl)
        }
        .scrollEdgeEffectStyle(.hard, for: .top)
        .task { await model.load(model.selected) }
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
