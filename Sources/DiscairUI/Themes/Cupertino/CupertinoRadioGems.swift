import DiscairAudio
import SwiftUI

struct CupertinoRadioGems: View {
    let state: AppState
    @State private var songs: [QueueItem] = []
    @State private var loading = false
    @State private var error: String?
    @State private var retry = 0

    private struct LoadKey: Equatable {
        let id: String?
        let revision: Int
        let retry: Int
    }

    var body: some View {
        let playlists = state.playlists
        let playlistID = playlists.radioGems?.id
        ScrollView {
            VStack(alignment: .leading, spacing: CU.Space.m) {
                HStack {
                    Text(PlaylistsModel.radioGemsName).font(CU.title(34)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { state.player.play(songs) } label: { Label("Play", systemImage: "play.fill") }
                        .buttonStyle(CapsuleButtonStyle(primary: true, small: true))
                        .disabled(loading || songs.isEmpty)
                }
                if !playlists.pending.isEmpty {
                    Text("Waiting for radio downloads to sync.")
                        .foregroundStyle(CU.textSecondary)
                }
                if let error = error ?? playlists.loadError {
                    CUErrorLine(message: error)
                    Button("Try Again") { retry += 1 }
                }
                if loading {
                    ProgressView().controlSize(.small)
                } else if songs.isEmpty && playlists.pending.isEmpty && error == nil && playlists.loadError == nil {
                    Text("Tracks you download from radio will appear here.")
                        .foregroundStyle(CU.textSecondary)
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                            Button { state.player.play(songs, startAt: index) } label: {
                                HStack {
                                    Text(song.title).lineLimit(1)
                                    Spacer()
                                    Text(song.artist).lineLimit(1).foregroundStyle(CU.textSecondary)
                                }
                                .padding(.vertical, CU.Space.xs)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu { AddToPlaylistMenu(state: state, songID: song.songID) }
                        }
                    }
                }
            }
            .padding(.horizontal, CU.Space.xl)
            .pageBottomClearance()
            .padding(.vertical, CU.Space.m)
        }
        .task(id: LoadKey(id: playlistID, revision: playlists.contentRevision, retry: retry)) {
            songs = []
            error = nil
            loading = true
            defer { if !Task.isCancelled { loading = false } }
            if retry > 0 || playlistID == nil { await playlists.load() }
            guard !Task.isCancelled, let id = playlists.radioGems?.id else { return }
            do {
                let songs = try await playlists.songs(for: id)
                guard !Task.isCancelled else { return }
                self.songs = songs
            } catch {
                guard !Task.isCancelled else { return }
                self.error = "Could not load tracks from Navidrome."
            }
        }
    }
}

struct AddToPlaylistMenu: View {
    let state: AppState
    let songID: String?

    var body: some View {
        if let songID, state.playlists.connected {
            Menu("Add to Playlist") {
                if state.playlists.radioGems == nil {
                    Button(PlaylistsModel.radioGemsName) { state.addToPlaylist(songID: songID, playlist: nil) }
                }
                ForEach(state.playlists.writable) { playlist in
                    Button(playlist.name) { state.addToPlaylist(songID: songID, playlist: playlist) }
                }
            }
            .disabled(state.playlists.isWriting)
        }
    }
}

struct SongActionsMenu<Actions: View>: View {
    let title: String
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        Menu(content: actions) { Image(systemName: "ellipsis") }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Actions for \(title)")
    }
}
