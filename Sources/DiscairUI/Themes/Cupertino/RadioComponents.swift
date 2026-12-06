import DiscairLibrarian
import SwiftUI

struct RadioSectionLabel: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .textCase(.uppercase)
            .font(CU.Font.eyebrow.weighted(.semibold))
            .tracking(0.88)
            .foregroundStyle(CU.textSecondary)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Also usable as a menu label when paired with a plain menu style.
struct RadioQuietChip<Label: View>: View {
    var selected = false
    @Environment(\.cuInPanel) private var inPanel
    @Environment(\.isEnabled) private var isEnabled
    @ViewBuilder let label: () -> Label

    var body: some View {
        let fill = inPanel ? CU.bgFillOnPanel : CU.bgFill
        label()
            .font(CU.Font.callout.font)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 11)
            .padding(.vertical, CU.Space.xs)
            .foregroundStyle(selected ? CU.content : CU.textSecondary)
            .background(selected ? CU.text : fill, in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.5)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension View {
    func radioAccentOutline(active: Bool, cornerRadius: CGFloat) -> some View {
        overlay {
            if active {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(CU.accent, lineWidth: 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

struct RadioArtworkTile: View {
    let station: RadioStation
    let lastPlayed: String
    let isPlaying: Bool
    let play: () -> Void

    @State private var hovered = false
    private let radius: CGFloat = 10

    var body: some View {
        Button(action: play) {
            VStack(alignment: .leading, spacing: CU.Space.xs) {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        GeometryReader { geometry in
                            let side = geometry.size.width
                            StationLogo(station: station, size: side, radiusFraction: radius / max(side, 1))
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if station.favourite {
                            Image(systemName: "star.fill")
                                .font(CU.Icon.small(.semibold))
                                .foregroundStyle(CU.text)
                                .padding(CU.Space.xs)
                                .background(CU.bgFill, in: Circle())
                                .padding(CU.Space.xs)
                        }
                    }
                    .overlay {
                        if hovered && !isPlaying {
                            Image(systemName: "play.fill")
                                .font(CU.Icon.row(.semibold))
                                .foregroundStyle(CU.text)
                                .frame(width: 32, height: 32)
                                .background(CU.bgFill, in: Circle())
                        }
                    }
                    .radioAccentOutline(active: isPlaying, cornerRadius: radius)
                    .accessibilityHidden(true)
                    .padding(.bottom, CU.Space.xs)

                Text(station.name)
                    .font(CU.Font.headline.font)
                    .foregroundStyle(CU.text)
                    .lineLimit(1)
                Group {
                    if isPlaying {
                        Text("Playing").foregroundStyle(CU.accentStrong)
                    } else {
                        Text(lastPlayed).foregroundStyle(CU.textSecondary)
                    }
                }
                .font(CU.Font.caption.font)
                .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel(station.name)
        .accessibilityValue(accessibilityStatus)
        .accessibilityHint(isPlaying ? "" : "Plays the station")
        .help(station.name)
    }

    private var accessibilityStatus: Text {
        let status = isPlaying ? Text("Playing") : Text(lastPlayed)
        if station.favourite { return Text("Favourite, \(status)") }
        return status
    }
}

/// The artwork and metadata select the station. The trailing action has its own hit target and focus.
struct RadioCompactStationRow<Artwork: View, Accessory: View>: View {
    let name: String
    let detail: String
    let trailingDetail: String
    var isPlaying = false
    var isSelected = false
    let select: () -> Void
    @ViewBuilder let artwork: () -> Artwork
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        HStack(spacing: 12) {
            Button(action: select) {
                HStack(spacing: 12) {
                    artwork()
                        .frame(width: 32, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .accessibilityHidden(true)
                        .frame(width: 36, alignment: .leading)
                    Text(name)
                        .font(CU.Font.body.font)
                        .foregroundStyle(isPlaying ? CU.accentStrong : CU.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    metadata(detail, width: 120)
                    metadata(trailingDetail, width: 90)
                }
                .lineLimit(1)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityValue(isPlaying ? "Playing" : "")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .help(name)
            accessory()
                .frame(width: 20)
        }
        .padding(.horizontal, CU.Space.xs)
        .padding(.vertical, 7)
        .background {
            if isPlaying {
                shape.fill(CU.accentTint)
            } else if isSelected {
                shape.fill(CU.bgFill)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(CU.separator)
                .frame(height: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func metadata(_ text: String, width: CGFloat) -> some View {
        Text(text)
            .font(CU.Font.callout.font)
            .foregroundStyle(CU.textSecondary)
            .frame(width: width, alignment: .leading)
            .help(text)
    }
}

/// Bottom-left radio artwork square: shows the live track's album artwork (falling back to the station logo),
/// a persistent top chip with red live dot + station name and stream quality beside it, and hover quick-actions
/// (Download, Open Artist, Open Album).
struct RadioLiveArtworkCard: View {
    let station: RadioStation
    let coverPath: String?
    let streamQuality: String?
    let compact: Bool
    let side: CGFloat
    let radiusFraction: CGFloat
    let downloadState: DownloadState
    let artistName: String?
    let hasSong: Bool
    let onDownload: () -> Void
    let onOpenArtist: () -> Void
    let onOpenAlbum: () -> Void
    /// Exposed for render tests so the hover overlay can be verified deterministically.
    var forceHover = false

    @State private var hovered = false

    private var showActions: Bool { (hovered || forceHover) && !compact }
    private var cornerRadius: CGFloat { side * radiusFraction }
    private var canDownload: Bool { downloadState == .ready }
    private var canOpenArtist: Bool {
        guard let artistName else { return false }
        return !artistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var downloadLabel: String {
        switch downloadState {
        case .owned, .done: "Owned"
        case .working: "Downloading"
        case .failed: "Retry"
        case .ready, .waiting, .none: "Download"
        }
    }

    private var downloadIcon: String {
        switch downloadState {
        case .owned, .done: "checkmark"
        case .working: "arrow.down.circle"
        case .failed: "arrow.clockwise"
        case .ready, .waiting, .none: "arrow.down"
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        LiveStationArtwork(station: station, coverPath: coverPath, size: side, radiusFraction: radiusFraction)
            .overlay(alignment: .topLeading) { topChips }
            .overlay(alignment: .bottom) {
                if showActions {
                    hoverActions
                }
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(CU.onMedia.opacity(0.10), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .onHover { hovered = $0 }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(station.name) live artwork")
    }

    private var topChips: some View {
        HStack(spacing: CU.Space.xs) {
            HStack(spacing: 5) {
                Circle()
                    .fill(CU.accent)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(station.name)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(CU.onMedia)
                    .lineLimit(1)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(CU.shadowInk.opacity(0.68), in: Capsule())
            .overlay(Capsule().strokeBorder(CU.onMedia.opacity(0.14), lineWidth: 0.5))

            if !compact, let quality = streamQuality, !quality.isEmpty {
                Text(quality)
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(CU.onMedia.opacity(0.9))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(CU.shadowInk.opacity(0.68), in: Capsule())
                    .overlay(Capsule().strokeBorder(CU.onMedia.opacity(0.14), lineWidth: 0.5))
                    .layoutPriority(1)
            }
        }
        .padding(CU.Space.s)
        .frame(maxWidth: side, alignment: .leading)
        .allowsHitTesting(false)
    }

    private var hoverActions: some View {
        HStack(spacing: CU.Space.xs) {
            Button(action: onDownload) {
                Label(downloadLabel, systemImage: downloadIcon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(CU.onMedia)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, CU.Space.s)
                    .frame(height: 28)
                    .background(CU.onMedia.opacity(canDownload || downloadState == .failed ? 0.22 : 0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!(canDownload || downloadState == .failed))
            .opacity(canDownload || downloadState == .failed ? 1 : 0.65)
            .help(downloadLabel)
            .accessibilityLabel(downloadLabel)

            Button(action: onOpenArtist) {
                Image(systemName: "person.fill")
                    .font(CU.Icon.small(.semibold))
                    .foregroundStyle(CU.onMedia)
                    .frame(width: 28, height: 28)
                    .background(CU.onMedia.opacity(0.18), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!canOpenArtist)
            .opacity(canOpenArtist ? 1 : 0.45)
            .help(canOpenArtist ? "Open artist \(artistName ?? "")" : "Artist unavailable")
            .accessibilityLabel(canOpenArtist ? "Open artist \(artistName ?? "")" : "Open artist")

            Button(action: onOpenAlbum) {
                Image(systemName: "square.stack.fill")
                    .font(CU.Icon.small(.semibold))
                    .foregroundStyle(CU.onMedia)
                    .frame(width: 28, height: 28)
                    .background(CU.onMedia.opacity(0.18), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!hasSong)
            .opacity(hasSong ? 1 : 0.45)
            .help(hasSong ? "Open album" : "Album unavailable")
            .accessibilityLabel("Open album")
        }
        .padding(.horizontal, CU.Space.s)
        .padding(.bottom, CU.Space.s)
        .padding(.top, 26)
        .background(
            LinearGradient(
                colors: [CU.shadowInk.opacity(0.86), CU.shadowInk.opacity(0.32), .clear],
                startPoint: .bottom,
                endPoint: .top
            )
        )
    }
}
