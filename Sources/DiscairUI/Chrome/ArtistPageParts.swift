import AppKit
import DiscairLibrarian
import SwiftUI

/// The artist's biography from the Librarian, four lines until "Read more" (the web and Android pages do the same).
/// Supports switching between cached localized biographies when the server returns multiple languages.
struct ArtistBio: View {
    let state: AppState
    @State private var expanded = false
    @State private var selectedLang: String?

    private var availableLanguages: [String] {
        let langs = Array((state.related.artistIdentity?.biographies ?? [:]).keys)
        return Self.sortedLanguages(langs)
    }

    private var activeEntry: (text: String, source: String?, url: URL?, lang: String?)? {
        let bios = state.related.artistIdentity?.biographies ?? [:]
        if let lang = selectedLang, let localized = bios[lang], !localized.bio.isEmpty {
            return (localized.bio, localized.source ?? "wikipedia", localized.url, lang)
        }
        if let firstLang = availableLanguages.first, let localized = bios[firstLang], !localized.bio.isEmpty, state.related.bio == nil {
            return (localized.bio, localized.source ?? "wikipedia", localized.url, firstLang)
        }
        if let text = state.related.bio, !text.isEmpty {
            let matchingLang = availableLanguages.first { bios[$0]?.bio == text }
            let url = matchingLang.flatMap { bios[$0]?.url }
            return (text, state.related.bioSource, url, matchingLang)
        }
        return nil
    }

    var body: some View {
        if let entry = activeEntry {
            cupertinoBody(entry.text, source: entry.source, url: entry.url, lang: entry.lang)
                .onChange(of: state.selectedArtist.id) { _, _ in
                    selectedLang = nil
                    expanded = false
                }
        }
    }

    /// Cupertino: a left-aligned biography in the same leading column as the portrait and album grid.
    private func cupertinoBody(_ text: String, source: String?, url: URL?, lang: String?) -> some View {
        let paragraphs = BioParagraphs.split(text)
        let isRTL = Self.isRightToLeft(lang)
        let langs = availableLanguages
        return VStack(alignment: .leading, spacing: 10) {
            if langs.count > 1 {
                HStack(spacing: 6) {
                    ForEach(langs, id: \.self) { code in
                        let active = (lang ?? langs.first) == code
                        Button {
                            selectedLang = code
                            expanded = false
                        } label: {
                            Text(Self.languageLabel(code))
                                .font(.system(size: 11, weight: .semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(active ? CU.accent : CU.bgFill, in: Capsule())
                                .foregroundStyle(active ? CU.onAccent : CU.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Biography in \(Self.languageName(code))")
                        .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array((expanded ? paragraphs : Array(paragraphs.prefix(1))).enumerated()), id: \.offset) { _, p in
                    JustifiedText(text: p, size: 14, lineLimit: expanded ? 0 : 4, alignment: isRTL ? .right : .left)
                }
            }
            .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
            HStack(spacing: 12) {
                if text.count > 280 {
                    Button(expanded ? "Show less" : "Read more") { expanded.toggle() }
                        .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(CU.accent)
                }
                if let s = source, !s.isEmpty {
                    let label = Self.formattedSource(s)
                    if let url {
                        Link(label, destination: url).font(.system(size: 11)).foregroundStyle(CU.textSecondary)
                    } else {
                        Text(label).font(.system(size: 11)).foregroundStyle(CU.textSecondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 44).padding(.bottom, 10)
        .accessibilityElement(children: .contain)
    }

    static func sortedLanguages(_ codes: [String]) -> [String] {
        let priority = ["en": 0, "fr": 1, "ar": 2, "am": 3]
        return codes.sorted { lhs, rhs in
            let l = priority[lhs.lowercased()] ?? 99
            let r = priority[rhs.lowercased()] ?? 99
            return l != r ? l < r : lhs < rhs
        }
    }

    static func isRightToLeft(_ lang: String?) -> Bool {
        guard let code = lang?.lowercased() else { return false }
        return code == "ar" || code.hasPrefix("ar-") || code == "he" || code == "fa" || code == "ur"
    }

    static func languageLabel(_ code: String) -> String {
        code.uppercased()
    }

    static func languageName(_ code: String) -> String {
        switch code.lowercased() {
        case "en": "English"
        case "fr": "French"
        case "ar": "Arabic"
        case "am": "Amharic"
        default: code.uppercased()
        }
    }

    static func formattedSource(_ raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "apple_music": "Apple Music"
        case "wikidata", "wikipedia": "Wikipedia"
        case "deezer": "Deezer"
        default: raw
        }
    }
}

/// Fully justified, selectable text (SwiftUI's Text cannot justify). Wraps at the width it is offered; `lineLimit` 0 is no limit.
struct JustifiedText: NSViewRepresentable {
    let text: String
    var size: CGFloat = 14
    var lineLimit = 0
    var alignment: NSTextAlignment = .justified

    final class Coordinator {
        struct Key: Equatable {
            let text: String
            let size: CGFloat
            let lineLimit: Int
            let alignment: NSTextAlignment
        }
        var lastApplied: Key?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSTextField {
        let f = NSTextField(wrappingLabelWithString: "")
        f.isSelectable = true
        f.drawsBackground = false
        f.clipsToBounds = true
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return f
    }

    func updateNSView(_ f: NSTextField, context: Context) {
        let key = Coordinator.Key(text: text, size: size, lineLimit: lineLimit, alignment: alignment)
        guard context.coordinator.lastApplied != key else { return }
        context.coordinator.lastApplied = key
        apply(to: f)
    }

    func apply(to f: NSTextField) {
        let font = NSFont.systemFont(ofSize: size)
        let color = NSColor(CU.text)
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineSpacing = 3
        style.lineBreakMode = .byWordWrapping
        f.font = font
        f.textColor = color
        f.alignment = alignment
        f.allowsEditingTextAttributes = true
        f.attributedStringValue = NSAttributedString(string: text, attributes: [
            .font: font, .paragraphStyle: style, .foregroundColor: color])
        f.maximumNumberOfLines = lineLimit
        f.usesSingleLineMode = false
        f.lineBreakMode = .byWordWrapping
        f.cell?.wraps = true
        f.cell?.isScrollable = false
        f.cell?.truncatesLastVisibleLine = lineLimit > 0
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView f: NSTextField, context: Context) -> CGSize? {
        let w = proposal.width ?? 600
        guard w.isFinite, w > 0 else { return nil }
        f.preferredMaxLayoutWidth = w
        let h = f.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: w, height: .greatestFiniteMagnitude)).height ?? 20
        return CGSize(width: w, height: ceil(h))
    }
}

/// A numbered list of the artist's most listened songs with listen counts; an owned song shows a check, one the library
/// lacks gets a Get when the source names its album.
struct TopSongsPanel: View {
    let state: AppState
    static let width: CGFloat = 310
    private static let shown = 5
    @State private var all = false

    var body: some View {
        let songs = state.related.topSongs
        if !songs.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("Top tracks").font(CU.title(20))
                    .padding(.bottom, 8).accessibilityAddTraits(.isHeader)
                ForEach(all ? songs : Array(songs.prefix(Self.shown))) { s in row(s) }
                if songs.count > Self.shown {
                    action(all ? "Fewer" : "All top tracks", primary: false) { all.toggle() }.padding(.top, 8)
                }
            }
            .frame(width: Self.width, alignment: .leading)
            .accessibilityElement(children: .contain)
        }
    }

    @ViewBuilder private func action(_ title: String, primary: Bool, _ run: @escaping () -> Void) -> some View {
        Button(title, action: run).buttonStyle(CapsuleButtonStyle(primary: primary, small: true))
    }

    private func row(_ s: TopSongEntry) -> some View {
        HStack(spacing: 10) {
            Text("\(s.rank)").font(.system(size: 15, weight: .bold)).monospacedDigit()
                .foregroundStyle(CU.textSecondary).frame(width: 24, alignment: .trailing)
            VStack(alignment: .leading, spacing: 1) {
                Text(s.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text([s.album, s.listensText.map { "\($0) listens" }].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 11)).opacity(0.65).lineLimit(1)
            }
            Spacer(minLength: 4)
            if s.owned {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("In your library")
            } else if let album = s.album, s.downloadEligible != false {
                let item = AlbumItem(id: 9000 + s.rank, title: album, artist: s.artist ?? state.selectedArtist.name, year: 0, genre: "", format: "", owned: false,
                                     hue: LibraryModel.hue(for: album))
                let label = state.acquisition.buttonLabel(for: item, song: s.name)
                action(label, primary: true) { state.actions.getSong(album: item, title: s.name, trackNumber: nil) }
                    .disabled(!state.acquisition.canGet(item, song: s.name)).help(state.acquisition.detail(for: item, song: s.name))
                    .accessibilityLabel("Get \(s.name)")
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }
}
