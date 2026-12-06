import DiscairLibrarian
import SwiftUI

/// Compact row of alternate credited spellings and localized names on an owned artist page.
struct ArtistAlternateSpellingsRow: View {
    let primaryName: String
    let identity: ArtistIdentityMetadata?
    @State private var showAll = false

    private static let collapsedLimit = 6

    var body: some View {
        let spellings = identity?.alternateSpellings(excluding: primaryName) ?? []
        if !spellings.isEmpty {
            let visible = showAll ? spellings : Array(spellings.prefix(Self.collapsedLimit))
            VStack(alignment: .leading, spacing: 6) {
                Text("Also credited as")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(CU.textSecondary)
                WrappingPillStack(items: visible)
                if spellings.count > Self.collapsedLimit {
                    Button(showAll ? "Show fewer spellings" : "Show all \(spellings.count) spellings") {
                        showAll.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(CU.accent)
                }
            }
            .padding(.top, 12)
            .accessibilityElement(children: .contain)
        }
    }
}

/// Static curated archive and reissue-label links surfaced on an owned artist page.
struct ArtistContextLinksSection: View {
    let links: [ArtistContextLink]

    var body: some View {
        if !links.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Archives & Labels")
                    .font(CU.title(20))
                    .padding(.top, ArtistSpacing.beforeHeading)
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(links) { link in
                        if let url = link.url {
                            Link(destination: url) {
                                HStack(alignment: .top, spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 8) {
                                            Text(link.title)
                                                .font(CU.Font.body.weighted(.semibold))
                                                .foregroundStyle(CU.text)
                                            Text(Self.categoryLabel(link.category))
                                                .font(.system(size: 10, weight: .semibold))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(CU.bgFill, in: Capsule())
                                                .foregroundStyle(CU.textSecondary)
                                        }
                                        if !link.description.isEmpty {
                                            Text(link.description)
                                                .font(CU.Font.callout.weighted(.regular))
                                                .foregroundStyle(CU.textSecondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                    Spacer(minLength: 8)
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(CU.textSecondary)
                                        .padding(.top, 3)
                                }
                                .padding(12)
                                .background(CU.bgFill.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(link.title), \(Self.categoryLabel(link.category))")
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
        }
    }

    static func categoryLabel(_ category: String) -> String {
        switch category.lowercased() {
        case "archive": "Archive"
        case "label": "Reissue Label"
        default: category.capitalized
        }
    }
}

/// Sheet presenting unified library entries, owner merge/split overrides, Discogs anchor, external IDs, neighbors, and portrait attribution.
struct ArtistIdentitySheet: View {
    let state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var discogsInput = ""
    @State private var mergeCandidateID = ""
    @State private var busy = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    private var identity: ArtistIdentityMetadata? { state.related.artistIdentity }
    private var primaryArtistID: String? { identity?.canonicalID ?? state.selectedArtist.remoteID }

    private var mergeableArtists: [ArtistItem] {
        let existing = Set((identity?.navidromeIDs ?? []) + [primaryArtistID].compactMap { $0 })
        return state.library.artists
            .filter { artist in
                guard let remoteID = artist.remoteID, !remoteID.isEmpty else { return false }
                return !existing.contains(remoteID)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Identity & Sources")
                        .font(CU.title(20))
                        .foregroundStyle(CU.text)
                        .accessibilityAddTraits(.isHeader)
                    Text(state.selectedArtist.name)
                        .font(CU.Font.callout.weighted(.regular))
                        .foregroundStyle(CU.textSecondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(CapsuleButtonStyle(small: true))
            }
            .padding(20)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let statusMessage {
                        Text(statusMessage)
                            .font(CU.Font.callout.weighted(.medium))
                            .foregroundStyle(.green)
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .font(CU.Font.callout.weighted(.medium))
                            .foregroundStyle(.red)
                    }

                    unifiedLibrarySection
                    discogsAnchorSection
                    providerIDsSection
                    neighborsSection
                    portraitAttributionSection
                }
                .padding(20)
            }
        }
        .frame(width: 540, height: 560)
        .foregroundStyle(CU.text)
        .background(CU.content)
        .tint(CU.accent)
        .onAppear {
            discogsInput = identity?.providerIDs["discogs"]?.first ?? ""
        }
    }

    @ViewBuilder private var unifiedLibrarySection: some View {
        let linkedIDs = identity?.navidromeIDs ?? []
        VStack(alignment: .leading, spacing: 8) {
            Text("Library entries")
                .font(CU.Font.callout.weighted(.semibold))
                .foregroundStyle(CU.textSecondary)
                .accessibilityAddTraits(.isHeader)

            if linkedIDs.count > 1, let primaryID = primaryArtistID {
                Text("\(linkedIDs.count) Navidrome artist entries are unified under this page.")
                    .font(CU.Font.callout.weighted(.regular))
                    .foregroundStyle(CU.textSecondary)
                ForEach(linkedIDs, id: \.self) { memberID in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(artistName(for: memberID))
                                .font(CU.Font.body.weighted(.medium))
                                .foregroundStyle(CU.text)
                            Text(memberID == primaryID ? "Canonical ID · \(memberID)" : memberID)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(CU.textSecondary)
                        }
                        Spacer()
                        if memberID != primaryID {
                            Button("Split") {
                                runAction(success: "Split artist entry and blocked automatic merge.") {
                                    _ = try await state.related.updateArtistIdentity(
                                        artistID: primaryID,
                                        otherID: memberID,
                                        action: .different,
                                        artistName: state.selectedArtist.name,
                                        librarian: state.session?.librarian
                                    )
                                }
                            }
                            .buttonStyle(CapsuleButtonStyle(small: true))
                            .disabled(busy)

                            Button("Reset") {
                                runAction(success: "Cleared manual decision for this pair.") {
                                    _ = try await state.related.updateArtistIdentity(
                                        artistID: primaryID,
                                        otherID: memberID,
                                        action: .automatic,
                                        artistName: state.selectedArtist.name,
                                        librarian: state.session?.librarian
                                    )
                                }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CU.textSecondary)
                            .disabled(busy)
                        }
                    }
                    .padding(10)
                    .background(CU.bgFill.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            } else {
                Text("This page currently maps to a single library artist entry.")
                    .font(CU.Font.callout.weighted(.regular))
                    .foregroundStyle(CU.textSecondary)
            }

            if let primaryID = primaryArtistID, !mergeableArtists.isEmpty {
                HStack(spacing: 8) {
                    Picker("Merge with", selection: $mergeCandidateID) {
                        Text("Select another library artist…").tag("")
                        ForEach(mergeableArtists) { artist in
                            Text(artist.name).tag(artist.remoteID ?? "")
                        }
                    }
                    .labelsHidden()
                    Button("Merge") {
                        let target = mergeCandidateID
                        guard !target.isEmpty else { return }
                        runAction(success: "Merged library artist entry into this page.") {
                            _ = try await state.related.updateArtistIdentity(
                                artistID: primaryID,
                                otherID: target,
                                action: .same,
                                canonicalID: primaryID,
                                artistName: state.selectedArtist.name,
                                librarian: state.session?.librarian
                            )
                            mergeCandidateID = ""
                        }
                    }
                    .buttonStyle(CapsuleButtonStyle(primary: true, small: true))
                    .disabled(busy || mergeCandidateID.isEmpty)
                }
                .padding(.top, 4)
            }
        }
    }

    @ViewBuilder private var discogsAnchorSection: some View {
        if let primaryID = primaryArtistID {
            VStack(alignment: .leading, spacing: 8) {
                Text("Discogs anchor")
                    .font(CU.Font.callout.weighted(.semibold))
                    .foregroundStyle(CU.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                Text("Pin a verified numeric Discogs artist ID to anchor crosswalk matching.")
                    .font(CU.Font.callout.weighted(.regular))
                    .foregroundStyle(CU.textSecondary)
                HStack(spacing: 8) {
                    TextField("Numeric Discogs artist ID", text: $discogsInput)
                        .textFieldStyle(.roundedBorder)
                    Button("Save") {
                        let cleaned = discogsInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard Self.isValidDiscogsID(cleaned) else {
                            errorMessage = "Enter a positive numeric Discogs artist ID."
                            return
                        }
                        runAction(success: "Saved Discogs anchor \(cleaned).") {
                            _ = try await state.related.updateArtistDiscogsAnchor(
                                artistID: primaryID,
                                discogsID: cleaned,
                                artistName: state.selectedArtist.name,
                                librarian: state.session?.librarian
                            )
                        }
                    }
                    .buttonStyle(CapsuleButtonStyle(primary: true, small: true))
                    .disabled(busy || discogsInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button("Clear") {
                        runAction(success: "Cleared Discogs anchor.") {
                            _ = try await state.related.updateArtistDiscogsAnchor(
                                artistID: primaryID,
                                discogsID: nil,
                                artistName: state.selectedArtist.name,
                                librarian: state.session?.librarian
                            )
                            discogsInput = ""
                        }
                    }
                    .buttonStyle(CapsuleButtonStyle(small: true))
                    .disabled(busy)
                }
            }
        }
    }

    @ViewBuilder private var providerIDsSection: some View {
        let rows = Self.formattedProviderIDs(identity?.providerIDs ?? [:])
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Verified external IDs")
                    .font(CU.Font.callout.weighted(.semibold))
                    .foregroundStyle(CU.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(rows, id: \.id) { row in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(row.label)
                            .foregroundStyle(CU.textSecondary)
                            .frame(width: 110, alignment: .leading)
                        if let url = row.url {
                            Link(row.value, destination: url)
                        } else {
                            Text(row.value)
                                .foregroundStyle(CU.text)
                                .textSelection(.enabled)
                        }
                    }
                    .font(CU.Font.body.weighted(.regular))
                }
            }
        }
    }

    @ViewBuilder private var neighborsSection: some View {
        let neighbors = (identity?.neighbors ?? []).filter { ($0.name?.isEmpty == false) }
        if !neighbors.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Related people & labels")
                    .font(CU.Font.callout.weighted(.semibold))
                    .foregroundStyle(CU.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(neighbors.prefix(12)) { neighbor in
                    HStack(spacing: 8) {
                        Text(neighbor.name ?? neighbor.remoteID)
                            .font(CU.Font.body.weighted(.medium))
                            .foregroundStyle(CU.text)
                        Spacer()
                        if let role = neighbor.role, !role.isEmpty {
                            Text(role)
                                .font(CU.Font.callout.weighted(.regular))
                                .foregroundStyle(CU.textSecondary)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var portraitAttributionSection: some View {
        if let sourceURL = identity?.portrait?.sourceURL {
            VStack(alignment: .leading, spacing: 6) {
                Text("Portrait attribution")
                    .font(CU.Font.callout.weighted(.semibold))
                    .foregroundStyle(CU.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                Link("View portrait source on Wikimedia Commons", destination: sourceURL)
                    .font(CU.Font.body.weighted(.regular))
            }
        }
    }

    private func artistName(for remoteID: String) -> String {
        if let match = state.library.artists.first(where: { $0.remoteID == remoteID }) {
            return match.name
        }
        return remoteID == primaryArtistID ? state.selectedArtist.name : remoteID
    }

    private func runAction(success: String, operation: @escaping () async throws -> Void) {
        busy = true
        statusMessage = nil
        errorMessage = nil
        Task {
            defer { busy = false }
            do {
                try await operation()
                statusMessage = success
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    static func isValidDiscogsID(_ raw: String) -> Bool {
        guard !raw.isEmpty, raw.count <= 20, raw.first != "0" else { return false }
        return raw.allSatisfy(\.isASCII) && raw.allSatisfy(\.isNumber)
    }

    struct ProviderRow: Equatable {
        let id: String
        let label: String
        let value: String
        let url: URL?
    }

    static func formattedProviderIDs(_ map: [String: [String]]) -> [ProviderRow] {
        let order = ["qid", "mbid", "discogs", "viaf", "isni", "bnf", "loc", "apple", "deezer"]
        let sortedKeys = map.keys.sorted { lhs, rhs in
            let l = order.firstIndex(of: lhs) ?? 99
            let r = order.firstIndex(of: rhs) ?? 99
            return l != r ? l < r : lhs < rhs
        }
        var rows: [ProviderRow] = []
        for key in sortedKeys {
            for value in map[key] ?? [] where !value.isEmpty {
                rows.append(ProviderRow(
                    id: "\(key):\(value)",
                    label: providerLabel(key),
                    value: value,
                    url: providerURL(key: key, value: value)
                ))
            }
        }
        return rows
    }

    static func providerLabel(_ key: String) -> String {
        switch key.lowercased() {
        case "qid": "Wikidata"
        case "mbid": "MusicBrainz"
        case "discogs": "Discogs"
        case "viaf": "VIAF"
        case "isni": "ISNI"
        case "bnf": "BnF"
        case "loc": "Library of Congress"
        case "apple": "Apple Music"
        case "deezer": "Deezer"
        default: key.uppercased()
        }
    }

    static func providerURL(key: String, value: String) -> URL? {
        switch key.lowercased() {
        case "qid": URL(string: "https://www.wikidata.org/wiki/\(value)")
        case "mbid": URL(string: "https://musicbrainz.org/artist/\(value)")
        case "discogs": URL(string: "https://www.discogs.com/artist/\(value)")
        case "viaf": URL(string: "https://viaf.org/viaf/\(value)")
        case "deezer": URL(string: "https://www.deezer.com/artist/\(value)")
        default: nil
        }
    }
}

/// Simple wrapping flow layout for alternate spelling pills without relying on external layout libraries.
private struct WrappingPillStack: View {
    let items: [String]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(items, id: \.self) { text in
                Text(text)
                    .font(.system(size: 12))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(CU.bgFill, in: Capsule())
                    .foregroundStyle(CU.text)
                    .lineLimit(1)
            }
        }
    }
}
