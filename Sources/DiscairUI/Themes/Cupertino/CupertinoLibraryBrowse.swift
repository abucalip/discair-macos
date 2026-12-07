import DiscairLibrarian
import SwiftUI

struct LibraryBrowseRequest: Hashable {
    let connection: Int
    let query: String
    var filter: String?
    var sort: String?
    var ascending = true
}

/// Place in lazy scroll content so approaching the end triggers the next cursor.
struct LibraryBrowseFooter<Item: Decodable & Sendable>: View {
    let page: LibraryBrowsePage<Item>
    let request: LibraryBrowseRequest
    let fetch: LibraryBrowsePage<Item>.Fetch
    var prefetch = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if page.loading {
                ProgressView().controlSize(.small).accessibilityLabel("Loading library")
            } else if let message = page.error {
                CUErrorLine(message: message)
                Button("Try again") { Task { await next() } }
            } else if page.nextCursor != nil {
                Button("Load more") { Task { await next() } }
            } else if page.total == 0 {
                Text("No matches.").foregroundStyle(CU.textSecondary)
            }
        }
        .padding(.vertical, 8)
        .task(id: page.nextCursor != nil && prefetch ? request : nil) {
            guard let cursor = page.nextCursor, prefetch, page.error == nil else { return }
            // The task starts when the footer scrolls into view. A new cursor alone
            // does not start another request while the footer stays on screen.
            await page.more(from: cursor, fetch)
        }
    }

    private func next() async {
        if page.nextCursor != nil { await page.more(fetch) }
        else { await page.start(fetch) }
    }
}

struct CupertinoLibraryGenres: View {
    let state: AppState
    let query: String
    @State private var genres: [LibraryGenre] = []
    @State private var error: String?
    @State private var loading = false
    @State private var retry = 0

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if state.libraryBrowse.client == nil {
                    Text("Connect to Librarian in Settings to browse genres.")
                } else if loading {
                    ProgressView().controlSize(.small)
                } else if let error {
                    CUErrorLine(message: error)
                    Button("Try again") { retry += 1 }
                } else {
                    let shown = genres.filter { LibrarySearch.matches([$0.name], query: query) }
                    if shown.isEmpty { Text("No genres match.") }
                    ForEach(shown, id: \.tag) { genre in
                        Button { state.open(genre: genre) } label: {
                            HStack {
                                Text(genre.name)
                                Spacer()
                                Text("\(genre.albumCount.formatted()) albums · \(genre.songCount.formatted()) songs")
                                    .foregroundStyle(CU.textSecondary)
                                Image(systemName: "chevron.right")
                                    .font(CU.Font.caption.font)
                                    .foregroundStyle(CU.textTertiary)
                                    .accessibilityHidden(true)
                            }
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .font(CU.Font.body.weighted(.regular))
            .padding(.horizontal, CU.Space.xl)
            .pageBottomClearance()
        }
        .task(id: [state.libraryBrowse.connection, retry]) {
            genres = []
            error = nil
            loading = false
            guard let client = state.libraryBrowse.client else { return }
            loading = true
            do {
                let items = try await client.libraryGenres()
                guard !Task.isCancelled else { return }
                genres = items
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
            }
            loading = false
        }
    }
}
