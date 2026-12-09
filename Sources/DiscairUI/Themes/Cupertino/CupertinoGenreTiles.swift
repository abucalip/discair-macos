import DiscairLibrarian
import SwiftUI

struct GenreHeroTile: View {
    let item: GenreListRules.RankedGenre
    let rank: Int
    let open: (LibraryGenre) -> Void
    let shuffle: (LibraryGenre) -> Void
    @State private var hovered = false

    private var genre: LibraryGenre { item.genre }
    private var columns: Int { rank == 1 ? 3 : 2 }
    private var stats: String {
        [item.plays.map { genreCount($0, "play") }, genreCount(genre.albumCount, "album")]
            .compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        Button { open(genre) } label: {
            mosaic
                .overlay {
                    LinearGradient(stops: [.init(color: CU.shadowInk.opacity(0), location: 0.35),
                                           .init(color: CU.shadowInk.opacity(0.75), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: CU.Space.xs) {
                        Text(item.plays.map { "#\(rank) · \(genreCount($0, "play").uppercased())" } ?? "#\(rank)")
                            .font(CU.Font.eyebrow.font).tracking(CU.Font.eyebrow.tracking)
                        Text(genre.name).font(rank == 1 ? CU.title(34) : CU.Font.title1.font)
                        Text(stats).font(CU.Font.callout.font).opacity(0.85)
                    }
                    .foregroundStyle(CU.onMedia)
                    .lineLimit(1)
                    .padding(CU.Space.m)
                    .padding(.trailing, hovered && genre.songCount > 0 ? 32 : 0)
                }
                .clipShape(RoundedRectangle(cornerRadius: CU.Shell.rowRadius, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: CU.Shell.rowRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(genre.name), \(stats)")
        .accessibilityAction(named: Text("Shuffle \(genre.name)")) {
            if genre.songCount > 0 { shuffle(genre) }
        }
        .overlay(alignment: .bottomTrailing) {
            if hovered, genre.songCount > 0 {
                Button { shuffle(genre) } label: {
                    Image(systemName: "play.fill").font(CU.Icon.small(.semibold))
                        .foregroundStyle(CU.shadowInk)
                        .frame(width: 32, height: 32)
                        .background(CU.onMedia, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Shuffle \(genre.name)")
                .padding(CU.Space.m)
            }
        }
        .onHover { hovered = $0 }
    }

    private var mosaic: some View {
        GeometryReader { geometry in
            let covers = genre.coverIDs
            if covers.isEmpty {
                GenreArtwork(name: genre.name, coverID: nil, pixels: 0)
            } else {
                VStack(spacing: 0) {
                    ForEach(0..<columns, id: \.self) { row in
                        HStack(spacing: 0) {
                            ForEach(0..<columns, id: \.self) { column in
                                GenreArtwork(name: genre.name, coverID: covers[(row * columns + column) % covers.count],
                                             size: rank == 1 ? .display : .thumb)
                                    .frame(width: geometry.size.width / CGFloat(columns),
                                           height: geometry.size.height / CGFloat(columns))
                            }
                        }
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct GenreListRow: View {
    let genre: LibraryGenre
    let maxAlbums: Int
    @Environment(\.displayScale) private var displayScale
    let open: (LibraryGenre) -> Void
    @State private var hovered = false

    private var albumCount: String { genreCount(genre.albumCount, "album") }
    private var songCount: String { genreCount(genre.songCount, "track") }

    var body: some View {
        Button { open(genre) } label: {
            HStack(spacing: CU.Space.m) {
                covers
                Text(genre.name).font(CU.Font.body.weighted(.medium))
                    .foregroundStyle(CU.text).lineLimit(1)
                Spacer(minLength: 0)
                Capsule().fill(CU.bgFill)
                    .overlay(alignment: .leading) {
                        Capsule().fill(CU.accent.opacity(0.6))
                            .frame(width: 88 * CGFloat(genre.albumCount) / CGFloat(maxAlbums))
                    }
                    .frame(width: 88, height: CU.Space.xs)
                    .accessibilityHidden(true)
                Text("\(albumCount) · \(songCount)")
                    .font(CU.Font.body.font).foregroundStyle(CU.textSecondary)
                    .lineLimit(1)
                    .frame(minWidth: 158, alignment: .trailing)
                Image(systemName: "chevron.right").font(CU.Icon.small())
                    .foregroundStyle(CU.textTertiary).accessibilityHidden(true)
            }
            .padding(.horizontal, CU.Space.s)
            .frame(height: 40)
            .background(hovered ? CU.bgFill : Color.clear,
                        in: RoundedRectangle(cornerRadius: CUSegmentedSpec.chipRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(genre.name), \(albumCount), \(songCount)")
        .onHover { hovered = $0 }
        .overlay(alignment: .bottom) {
            Rectangle().fill(CU.separator).frame(height: 1 / displayScale).allowsHitTesting(false)
        }
    }

    private var covers: some View {
        let shape = RoundedRectangle(cornerRadius: CUSegmentedSpec.chipRadius, style: .continuous)
        return HStack(spacing: -CU.Space.s) {
            ForEach(0..<max(1, min(3, genre.coverIDs.count)), id: \.self) { index in
                GenreArtwork(name: genre.name, coverID: genre.coverIDs.isEmpty ? nil : genre.coverIDs[index], size: .thumb)
                    .frame(width: 28, height: 28)
                    .clipShape(shape)
                    .overlay { shape.strokeBorder(CU.content, lineWidth: 2) }
            }
        }
        .frame(width: 68, alignment: .leading)
        .accessibilityHidden(true)
    }
}
