import DiscairLibrarian
import SwiftUI

struct CupertinoCoverColor: View {
    let state: AppState
    private var model: DiscoveryModel { state.discovery }

    private static let swatches: [(hex: String, name: String)] = [
        ("dc2626", "Red"), ("ea580c", "Orange"), ("eab308", "Yellow"),
        ("16a34a", "Green"), ("3b82f6", "Blue"), ("9333ea", "Purple"),
        ("ec4899", "Pink"), ("18181b", "Black"), ("fafafa", "White"),
    ]

    var body: some View {
        let request = model.coverColorRequest
        VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 94), spacing: 8)], spacing: 8) {
                ForEach(Self.swatches, id: \.hex) { swatch in
                    swatchButton(hex: swatch.hex, name: swatch.name, selected: swatch.hex == request?.hex)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Cover colors")

            if let request {
                results(for: request)
            } else {
                Text("Choose a color to find matching album covers.")
                    .foregroundStyle(CU.textSecondary)
            }
        }
        .task(id: request) {
            if let request { await model.loadCoverColor(request) }
        }
    }

    private func swatchButton(hex: String, name: String, selected: Bool) -> some View {
        let rgb = UInt32(hex, radix: 16) ?? 0
        let color = Color(
            red: Double((rgb >> 16) & 255) / 255,
            green: Double((rgb >> 8) & 255) / 255,
            blue: Double(rgb & 255) / 255
        )
        return Button {
            model.selectCoverColor(hex)
        } label: {
            HStack(spacing: 5) {
                Circle().fill(color)
                    .overlay { Circle().strokeBorder(.secondary, lineWidth: 1) }
                    .frame(width: 13, height: 13)
                Text(name)
                if selected { Image(systemName: "checkmark") }
            }
        }
        .buttonStyle(.bordered)
        .tint(selected ? CU.accent : nil)
        .focusedValue(\.consumesSpaceKey, true)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private func results(for request: DiscoveryModel.CoverColorRequest) -> some View {
        switch model.coverColorPage {
        case .loading:
            ProgressView("Finding matching covers…").controlSize(.small)
        case .failed(let message):
            status(message, retrying: request.hex)
        case .loaded(let results):
            switch results.state {
            case .unavailable:
                status("ListenBrainz cover search is temporarily unavailable.", retrying: request.hex)
            case .unconfigured:
                status("Connect ListenBrainz in Settings, then try again.", retrying: request.hex)
            case .empty:
                Text("No covers matched this color.").foregroundStyle(CU.textSecondary)
            case .ready:
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 154), spacing: 12)], alignment: .leading, spacing: 12) {
                    ForEach(results.items) { result in
                        CoverColorCard(result: result) { state.open(album: DiscoveryModel.album(for: result)) }
                    }
                }
            }
        }
    }

    private func status(_ message: String, retrying hex: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message).foregroundStyle(CU.textSecondary)
            Button("Try again") { model.selectCoverColor(hex) }
                .buttonStyle(.bordered)
                .focusedValue(\.consumesSpaceKey, true)
        }
    }
}

private struct CoverColorCard: View {
    let result: CoverColorAlbum
    let open: () -> Void
    @Environment(\.artwork) private var artwork
    @State private var thumbnail: NSImage?

    private var ownership: String? {
        result.owned.map { $0 ? "In your library" : "Outside your library" }
    }

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 4) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(CU.bgFill)
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        if let thumbnail {
                            GeometryReader { bounds in
                                Image(nsImage: thumbnail).resizable().scaledToFill()
                                    .frame(width: bounds.size.width, height: bounds.size.height)
                            }
                        } else {
                            Image(systemName: "opticaldisc").foregroundStyle(CU.textSecondary)
                        }
                    }
                    .clipShape(.rect(cornerRadius: 8))
                    .accessibilityHidden(true)
                Text(result.album).font(CU.Font.title3.weighted(.semibold)).lineLimit(1)
                Text(result.artist).lineLimit(1).foregroundStyle(CU.textSecondary)
                if let ownership { Text(ownership).font(.caption).foregroundStyle(CU.textSecondary) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(8)
            .background(CU.bgPanel, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusedValue(\.consumesSpaceKey, true)
        .accessibilityLabel([result.album, result.artist, ownership].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Opens album details")
        .task(id: result.coverURL) {
            guard let url = result.coverURL else { return }
            let image = await artwork?.coverColorThumbnail(url)
            if !Task.isCancelled { thumbnail = image }
        }
    }
}
