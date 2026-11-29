import DiscairLibrarian
import SwiftUI

/// Sheet to pick an artist photo from Deezer, Apple Music, or Wikipedia, or reset to automatic.
struct ArtistPhotoPickerSheet: View {
    let artistName: String
    @Environment(\.artwork) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var payload: LibrarianClient.ArtistPhotoOptions?
    @State private var loading = true
    @State private var failed = false

    private var chosenURL: String? { payload?.chosen?.artworkUrl }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose an artist photo").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text("The photo you pick is used on every screen.").font(.callout).foregroundStyle(.secondary)
            if loading {
                ProgressView("Loading photos…")
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else if let options = payload?.options, !options.isEmpty {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 12)], spacing: 12) {
                        ForEach(options) { option in
                            let selected = option.artworkUrl == chosenURL
                            Button { Task { await pick(option) } } label: {
                                VStack(spacing: 4) {
                                    AsyncImage(url: URL(string: option.artworkUrl)) { phase in
                                        switch phase {
                                        case .success(let image):
                                            image.resizable().scaledToFill()
                                        default:
                                            Color.black.opacity(0.08)
                                        }
                                    }
                                    .frame(width: 120, height: 120)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.accentColor, lineWidth: selected ? 3 : 0))
                                    Text(option.source).font(.caption).lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(selected ? "\(option.source), current photo" : option.source)
                            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                        }
                    }
                }
            } else {
                Text("No artist photos found from Deezer, Apple Music, or Wikipedia.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
            }
            if failed { Text("Could not save the choice. Try again.").font(.callout).foregroundStyle(.red) }
            HStack {
                Button("Use automatic photo") { Task { await automatic() } }.disabled(chosenURL == nil)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 520, height: 420)
        .task {
            payload = await store?.artistImageOptions(name: artistName)
            loading = false
        }
    }

    private func pick(_ option: LibrarianClient.ArtistPhotoOption) async {
        guard let store else { return }
        if await store.setArtistImageChoice(name: artistName, artworkURL: option.artworkUrl, source: option.source) {
            failed = false
            dismiss()
        } else {
            failed = true
        }
    }

    private func automatic() async {
        guard let store else { return }
        if await store.clearArtistImageChoice(name: artistName) {
            failed = false
            dismiss()
        } else {
            failed = true
        }
    }
}
