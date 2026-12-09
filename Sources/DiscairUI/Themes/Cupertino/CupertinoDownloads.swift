import DiscairLibrarian
import SwiftUI

/// Downloads (redesign 5.3, mockup `downloads--default`): the Librarian's job list, one row per record with the four-circle
/// tracker, the state in words and a filter (All, Active, Needs you, Arrived). A failed row carries the only primary, Try again.
/// The state is always icon plus words, never colour alone. Dismiss only hides the row.
struct CupertinoDownloads: View {
    static let stepperColumnWidth: CGFloat = 70
    static let stepperWidth: CGFloat = stepperColumnWidth * CGFloat(CUChartMath.stageNames.count)
    static let actionWidth: CGFloat = 128
    /// Maximum width of the Downloads list card and its aligned "Clear ... imported" action (D5.3).
    static let maxListWidth: CGFloat = 1040

    let state: AppState
    @State private var filter: Filter = .all
    @State private var expandedJobs: Set<String> = []
    @State private var swapSheetTarget: (job: Acquisition, track: TrackProgress)?
    @State private var swapCandidates: [TrackCandidate] = []
    @State private var loadingCandidates = false

    private var acq: AcquisitionModel { state.acquisition }

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", active = "Active", needsYou = "Needs you", arrived = "Arrived"
        var id: String { rawValue }

        func includes(_ j: Acquisition) -> Bool {
            switch self {
            case .all: true
            case .active: j.phase == .working || j.phase == .queued
            case .needsYou: j.phase == .failed
            case .arrived: j.phase == .imported
            }
        }
    }

    var body: some View {
        let jobs = acq.sortedJobs
        let shown = jobs.filter(filter.includes)
        ScrollView {
            VStack(alignment: .leading, spacing: CU.Space.m) {
                HStack(alignment: .firstTextBaseline, spacing: CU.Space.m) {
                    VStack(alignment: .leading, spacing: CU.Space.xs) {
                        Text("Downloads").cuRole(CU.Font.largeTitle).foregroundStyle(CU.text).accessibilityAddTraits(.isHeader)
                        Text(summary(jobs)).cuRole(CU.Font.body).foregroundStyle(CU.textSecondary)
                    }
                    Spacer(minLength: CU.Space.s)
                    CUSegmented(Filter.allCases.map { (value: $0, label: $0.rawValue) }, selection: $filter, accessibilityName: "Show")
                }
                .padding(.top, CU.Space.xs)
                if acq.importedCount > 0 {
                    HStack {
                        Spacer(minLength: 0)
                        Button("Clear \(acq.importedCount) imported") { acq.dismissImported() }
                            .buttonStyle(CapsuleButtonStyle(small: true, outlined: true))
                    }
                    .frame(maxWidth: Self.maxListWidth)
                }
                automationBar
                    .frame(maxWidth: Self.maxListWidth, alignment: .leading)
                if jobs.isEmpty {
                    Text(state.session == nil || state.library.isLive ? "Nothing is downloading. Albums you Get appear here." : "Downloads are available in the running app.")
                        .cuRole(CU.Font.body).foregroundStyle(CU.textSecondary).padding(.top, CU.Space.s)
                } else if shown.isEmpty {
                    Text("Nothing in \(filter.rawValue.lowercased()) right now.").cuRole(CU.Font.body).foregroundStyle(CU.textSecondary).padding(.top, CU.Space.s)
                } else {
                    CUPanel {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { i, job in
                            if i > 0 { Divider() }
                            row(job)
                        }
                    }
                    .frame(maxWidth: Self.maxListWidth, alignment: .leading)
                }
            }
            .padding(.horizontal, CU.Space.xl)
            .pageBottomClearance()
        }
        .scrollEdgeEffectStyle(.hard, for: .top)
        .sheet(isPresented: Binding(
            get: { swapSheetTarget != nil },
            set: { if !$0 { swapSheetTarget = nil } }
        )) {
            if let target = swapSheetTarget {
                swapSourceSheet(job: target.job, track: target.track)
                    .tint(CU.accent)
            }
        }
    }

    private var automationBar: some View {
        CUPanel {
            HStack(spacing: CU.Space.m) {
                Label("Auto-switch slow tracks (< 100 KB/s for 10s)", systemImage: "bolt.horizontal.circle")
                    .font(CU.Font.callout.weighted(.regular))
                    .foregroundStyle(CU.text)
                Spacer(minLength: CU.Space.s)
                Toggle("Auto-switch", isOn: Binding(
                    get: { acq.autoSwitchEnabled },
                    set: { newValue in Task { await acq.setAutoSwitch(newValue) } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(CU.accent)
            }
            .padding(.vertical, 2)
        }
    }

    /// "2 on their way · 1 needs you · 3 arrived this week", with the zero parts left out so no count reads as a missing one.
    /// `updatedAt` is the Librarian's epoch seconds; "arrived this week" counts imports changed in the last seven days.
    private func summary(_ jobs: [Acquisition]) -> String {
        let way = jobs.filter { $0.phase == .working || $0.phase == .queued }.count
        let needs = jobs.filter { $0.phase == .failed }.count
        let weekAgo = Date().timeIntervalSince1970 - 7 * 86400
        let arrived = jobs.filter { $0.phase == .imported && ($0.updatedAt ?? 0) >= weekAgo }.count
        let parts = [way > 0 ? "\(way) on their way" : nil, needs > 0 ? "\(needs) needs you" : nil, arrived > 0 ? "\(arrived) arrived this week" : nil]
        let text = parts.compactMap { $0 }.joined(separator: " · ")
        return text.isEmpty ? "Nothing in progress." : text
    }

    private func stageStep(_ j: Acquisition) -> Int {
        j.phase == .imported ? CUChartMath.stageNames.count : HomeDashboard.stage(of: j).rawValue
    }

    private func row(_ j: Acquisition) -> some View {
        let failure = j.phase == .failed ? (j.details?.message ?? acq.statusLine(j)) : nil
        let tracks = j.details?.liveProgress?.tracks ?? []
        let hasTracks = j.status == "downloading" && !tracks.isEmpty
        let isExpanded = expandedJobs.contains(j.id)

        return VStack(alignment: .leading, spacing: CU.Space.s) {
            HStack(alignment: .top, spacing: CU.Space.m) {
                if hasTracks {
                    Button {
                        if isExpanded { expandedJobs.remove(j.id) } else { expandedJobs.insert(j.id) }
                    } label: {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(CU.textSecondary)
                            .frame(width: 18, height: 48)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isExpanded ? "Collapse tracks" : "Expand tracks")
                }
                CoverView(album: placeholderAlbum(j)).frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: CU.Space.xs) {
                    Text(j.title).cuRole(CU.Font.headline).foregroundStyle(CU.text).lineLimit(1)
                    Text(j.isSong ? "\(j.artist) · Track on \(j.details?.albumName ?? j.album)" : j.artist)
                        .cuRole(CU.Font.callout).foregroundStyle(CU.textSecondary).lineLimit(1)
                    if j.phase != .imported {
                        CUStageTracker(
                            step: stageStep(j),
                            progress: acq.fraction(j),
                            failed: j.phase == .failed,
                            failureReason: failure,
                            showsNames: true,
                            width: Self.stepperWidth,
                            columnWidth: Self.stepperColumnWidth
                        )
                            .padding(.top, CU.Space.xs)
                    }
                    stateLine(j, failure: failure)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    guard hasTracks else { return }
                    if isExpanded { expandedJobs.remove(j.id) } else { expandedJobs.insert(j.id) }
                }
                actions(j)
            }
            if hasTracks && isExpanded {
                Divider().padding(.leading, 26)
                VStack(spacing: 0) {
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                        if idx > 0 { Divider().padding(.leading, 26) }
                        trackRow(job: j, track: track)
                    }
                }
                .padding(.leading, 26)
            }
        }
        .padding(.vertical, CU.Space.s)
        .accessibilityElement(children: .contain)
    }

    private func trackRow(job: Acquisition, track: TrackProgress) -> some View {
        HStack(spacing: CU.Space.m) {
            Text(track.trackNumber.isEmpty ? "•" : track.trackNumber)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(CU.textSecondary)
                .frame(width: 24, alignment: .leading)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(track.title).cuRole(CU.Font.callout).foregroundStyle(CU.text).lineLimit(1)
                    if track.altPeer {
                        Text("peer: \(track.peer)")
                            .font(.system(size: 11))
                            .foregroundStyle(CU.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.14), in: Capsule())
                    }
                }
                HStack(spacing: 6) {
                    ProgressView(value: min(max(track.percent / 100.0, 0), 1))
                        .progressViewStyle(TrackProgressBarStyle())
                        .frame(width: 96)
                    Text("\(Int(track.percent))%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(CU.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            trackStateLabel(track)
                .frame(width: 150, alignment: .leading)

            Text(track.state == "done" ? "—" : formatSpeed(track.speedBytesPerSecond))
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(track.state == "slow" ? Color.orange : CU.textSecondary)
                .frame(width: 74, alignment: .trailing)

            HStack(spacing: 6) {
                if track.state != "done" && track.state != "skipped" {
                    Button("Swap Source") {
                        swapSheetTarget = (job, track)
                        swapCandidates = []
                        loadingCandidates = true
                        Task {
                            swapCandidates = await acq.trackCandidates(for: job, trackId: track.id)
                            loadingCandidates = false
                        }
                    }
                    .buttonStyle(CapsuleButtonStyle(small: true, outlined: true))
                    if track.state == "failed" {
                        Button("Retry") { Task { await acq.retryTrack(job, trackId: track.id) } }
                            .buttonStyle(CapsuleButtonStyle(small: true))
                    }
                    Button("Skip") { Task { await acq.skipTrack(job, trackId: track.id) } }
                        .buttonStyle(CapsuleButtonStyle(small: true, outlined: true))
                } else {
                    Text(track.state == "done" ? "Ready" : "Skipped")
                        .cuRole(CU.Font.callout)
                        .foregroundStyle(CU.textSecondary)
                }
            }
            .frame(width: 180, alignment: .trailing)
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder private func trackStateLabel(_ track: TrackProgress) -> some View {
        switch track.state {
        case "done":
            Label("Done", systemImage: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(CU.success)
        case "slow":
            let suffix = track.autoSwitchInSeconds.map { " · \($0)s" } ?? ""
            Label("Slow\(suffix)", systemImage: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(Color.orange)
        case "queued":
            Label("Queued", systemImage: "clock").font(.system(size: 12)).foregroundStyle(Color.orange)
        case "failed":
            Label("Failed", systemImage: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(Color.red)
        case "skipped":
            Label("Skipped", systemImage: "minus.circle").font(.system(size: 12)).foregroundStyle(CU.textSecondary)
        default:
            Label("Downloading", systemImage: "arrow.down.circle").font(.system(size: 12)).foregroundStyle(Color.accentColor)
        }
    }

    private func swapSourceSheet(job: Acquisition, track: TrackProgress) -> some View {
        VStack(alignment: .leading, spacing: CU.Space.m) {
            Text("Swap source for \"\(track.title)\"").cuRole(CU.Font.headline)
            Text("Cancels this track on \(track.peer) and downloads it from another peer. Other tracks keep going.")
                .cuRole(CU.Font.callout).foregroundStyle(CU.textSecondary)
            Button("Auto-pick best available peer") {
                swapSheetTarget = nil
                Task { await acq.swapTrackSource(job, trackId: track.id, candidate: nil) }
            }
            .buttonStyle(CapsuleButtonStyle(primary: true, small: false))
            Divider()
            if loadingCandidates {
                Text("Loading alternate peers…").cuRole(CU.Font.callout).foregroundStyle(CU.textSecondary)
            } else if swapCandidates.isEmpty {
                Text("No alternate peers cached for this track yet.").cuRole(CU.Font.callout).foregroundStyle(CU.textSecondary)
            } else {
                ForEach(swapCandidates) { cand in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cand.username).cuRole(CU.Font.callout).foregroundStyle(CU.text)
                            Text("\(cand.hasFreeUploadSlot ? "Free slot" : "Busy") · Queue: \(cand.queueLength)")
                                .font(.system(size: 11)).foregroundStyle(CU.textSecondary)
                        }
                        Spacer()
                        Text(formatSpeed(Double(cand.uploadSpeed)))
                            .font(.system(size: 12, design: .monospaced)).foregroundStyle(CU.textSecondary)
                        Button("Use") {
                            swapSheetTarget = nil
                            Task { await acq.swapTrackSource(job, trackId: track.id, candidate: cand) }
                        }
                        .buttonStyle(CapsuleButtonStyle(small: true))
                    }
                }
            }
            HStack {
                Spacer()
                Button("Close") { swapSheetTarget = nil }.buttonStyle(CapsuleButtonStyle(small: true, outlined: true))
            }
        }
        .padding(CU.Space.l)
        .frame(minWidth: 420)
    }

    private func formatSpeed(_ bps: Double) -> String {
        if bps <= 0 { return "0 KB/s" }
        let kbps = bps / 1024.0
        if kbps >= 1024.0 { return String(format: "%.1f MB/s", kbps / 1024.0) }
        return "\(Int(kbps)) KB/s"
    }

    /// The state in words under the tracker: the progress line while moving, the arrival line when in the library.
    @ViewBuilder private func stateLine(_ j: Acquisition, failure: String?) -> some View {
        if failure == nil {
            if j.phase == .imported {
                Label("In your library", systemImage: "checkmark.circle").font(CU.Font.callout.weighted(.regular)).foregroundStyle(CU.success)
            } else {
                let line = [acq.statusLine(j), acq.progressLine(j)].filter { !$0.isEmpty }.joined(separator: " · ")
                if !line.isEmpty { Text(line).cuRole(CU.Font.callout).foregroundStyle(CU.textSecondary) }
            }
        }
        if let rgid = j.details?.releaseGroupMBID { EditionCoverStrip(rgid: rgid) }
    }

    /// One action row. A failed row's Try again is the only primary on the page.
    private func actions(_ j: Acquisition) -> some View {
        VStack(alignment: .trailing, spacing: CU.Space.s) {
            if acq.canRetry(j) { Button("Try again") { Task { await acq.retry(j) } }.buttonStyle(CapsuleButtonStyle(primary: true, small: true, fullWidth: true)) }
            if acq.canSkip(j) { Button("Use next source") { Task { await acq.skipSource(j) } }.buttonStyle(CapsuleButtonStyle(small: true, fullWidth: true)) }
            if j.phase != .working || acq.canSkip(j) {
                Button("Dismiss") { acq.dismiss(j) }.buttonStyle(CapsuleButtonStyle(small: true, outlined: true, fullWidth: true))
            }
        }
        .frame(width: Self.actionWidth, alignment: .trailing)
    }

    /// The row's cover: the release's artwork is looked up by the same title and artist the library uses.
    private func placeholderAlbum(_ j: Acquisition) -> AlbumItem {
        state.library.albums.first { $0.title == j.title && $0.artist == j.artist }
            ?? AlbumItem(id: 0, title: j.album, artist: j.artist, year: 0, genre: "", format: "", owned: false, hue: LibraryModel.hue(for: j.title),
                         releaseGroupMBID: j.details?.releaseGroupMBID)
    }
}

private struct TrackProgressBarStyle: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        let fraction = min(max(configuration.fractionCompleted ?? 0, 0), 1)
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(CU.bgFill)
                if fraction > 0 {
                    Capsule()
                        .fill(CU.accent)
                        .frame(width: max(4, geo.size.width * fraction))
                }
            }
        }
        .frame(height: 5)
    }
}
