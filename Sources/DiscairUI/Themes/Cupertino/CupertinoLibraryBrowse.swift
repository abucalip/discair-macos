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
struct LibraryBrowseFooter<Item: Decodable & Sendable, Row>: View {
    let page: MappedBrowsePage<Item, Row>
    let request: LibraryBrowseRequest
    let fetch: MappedBrowsePage<Item, Row>.Fetch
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
