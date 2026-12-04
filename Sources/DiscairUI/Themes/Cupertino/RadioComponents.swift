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
