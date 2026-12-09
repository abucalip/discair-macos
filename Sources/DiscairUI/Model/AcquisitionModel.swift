import DiscairCore
import DiscairLibrarian
import Foundation
import Observation

/// How one Get button reads. Pending, requested and failed always differ by text, never by colour alone, and a Get is
/// never shown as done before the server answers (Android contract 5.3, honest states).
public enum GetState: Equatable, Sendable {
    case idle
    case pending
    case requested(String)
    case failed(String)
}

/// Get, Save, Not for me (with an Undo window), Never suggest and the job list behind the ticker and the Downloads badge.
/// Themes read this and call it through `DiscairActions`; the Librarian client stays behind it.
@MainActor
@Observable
public final class AcquisitionModel {
    public struct PendingDismissal: Equatable {
        public let artist: String
        public let title: String
        public let album: AlbumItem
    }

    public private(set) var jobs: [Acquisition] = []
    public private(set) var getStates: [String: GetState] = [:]
    public private(set) var saved: Set<String> = []
    /// Hidden from the lists: Not for me (until confirmed or undone) and Never suggest.
    private(set) var dismissed: Set<String> = []
    private(set) var dismissedArtists: Set<String> = []
    public private(set) var pending: PendingDismissal?
    /// The last failure the owner should see (a refused Save, a failed dismissal); cleared by `clearNotice()`.
    public private(set) var notice: String?
    public var autoSwitchEnabled: Bool = true

    private var librarian: LibrarianClient?
    private let undoWindow: Duration
    @ObservationIgnored private var commitTask: Task<Void, Never>?
    @ObservationIgnored private var pollTask: Task<Void, Never>?

    /// Jobs the owner cleared from the Downloads screen, with the `updated_at` they had. A cleared job comes back if the
    /// server changes it (a retry, a new status). Clearing only hides the card; it never touches files on the server.
    public private(set) var clearedJobs: [String: Double] = [:]
    @ObservationIgnored private let defaults: UserDefaults
    private static let clearedKey = "discair.clearedDownloads"
    private static let notifyKey = "discair.notifyGetFinished"

    /// A system notification when a Get ends (in your library, or failed). On by default; Settings.
    public var notifiesWhenFinished: Bool {
        didSet { defaults.set(notifiesWhenFinished, forKey: Self.notifyKey) }
    }
    /// Set by the app; previews and tests leave it empty, so they never notify.
    @ObservationIgnored public var notifier: GetNotifier?
    @ObservationIgnored private var detector = GetFinishedDetector()
    /// Called when a poll sees a Get become imported, so the app reads the library again (wired by `AppState`).
    @ObservationIgnored public var onImported: () async -> Void = {}

    /// In-app notes for Gets that just ended (imported or failed), shown above the Pipeline dock for 30 seconds, then
    /// they fade away. Independent of the system-notification switch: this is the app's own signal.
    public private(set) var toasts: [GetToast] = []
    @ObservationIgnored var toastLifetime: Duration = .seconds(30)
    static let maxToasts = 4

    func post(_ event: GetFinishedEvent) {
        let toast = GetToast(id: "\(event.id)-\(UUID().uuidString)", outcome: event.outcome, title: event.title, body: event.body)
        toasts.append(toast)
        if toasts.count > Self.maxToasts { toasts.removeFirst(toasts.count - Self.maxToasts) }
        let life = toastLifetime
        Task { [weak self] in
            try? await Task.sleep(for: life)
            self?.dismissToast(toast.id)
        }
    }

    public func dismissToast(_ id: String) { toasts.removeAll { $0.id == id } }

    public init(undoWindow: Duration = .seconds(6), defaults: UserDefaults = .standard) {
        self.undoWindow = undoWindow
        self.defaults = defaults
        clearedJobs = (defaults.dictionary(forKey: Self.clearedKey) as? [String: Double]) ?? [:]
        notifiesWhenFinished = defaults.object(forKey: Self.notifyKey) as? Bool ?? true
    }

    public func configure(librarian: LibrarianClient?) {
        self.librarian = librarian
        pollTask?.cancel()
        jobs = []
        detector.reset()
        guard librarian != nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                // Quick while something is moving, lazy otherwise. The SSE stream is a later step.
                let busy = self?.activeCount ?? 0 > 0
                try? await Task.sleep(for: .seconds(busy ? 4 : 30))
            }
        }
    }

    // MARK: Keys

    nonisolated static func key(artist: String, title: String) -> String { "\(artist.lowercased())|\(title.lowercased())" }
    nonisolated static func key(_ a: AlbumItem) -> String { key(artist: a.artist, title: a.title) }

    // MARK: Read

    public func isHidden(_ a: AlbumItem) -> Bool {
        dismissed.contains(Self.key(a)) || dismissedArtists.contains(a.artist.lowercased())
    }

    public func isSaved(_ a: AlbumItem) -> Bool { saved.contains(Self.key(a)) }

    /// The state from this session's own request, else from a matching job the server already has.
    public func state(for a: AlbumItem, song: String? = nil) -> GetState {
        let k = song.map { Self.key(artist: a.artist, title: "\($0)|\(a.title)") } ?? Self.key(a)
        if let s = getStates[k] { return s }
        if let song {
            if let job = jobs.first(where: {
                $0.isSong
                    && $0.artist.caseInsensitiveCompare(a.artist) == .orderedSame
                    && ($0.details?.albumName ?? "").caseInsensitiveCompare(a.title) == .orderedSame
                    && ($0.details?.trackTitle ?? "").caseInsensitiveCompare(song) == .orderedSame
            }) {
                return Self.describe(job)
            }
            return .idle
        }
        if let job = jobs.first(where: { $0.id == Self.key(a) }) { return Self.describe(job) }
        return .idle
    }

    static func describe(_ job: Acquisition) -> GetState {
        switch job.phase {
        case .working, .queued, .imported: .requested(statusText(job))
        case .failed: .failed(job.details?.message ?? statusText(job))
        case .other: .requested(statusText(job))
        }
    }

    nonisolated static func statusText(_ job: Acquisition) -> String {
        switch job.status {
        case "downloading":
            if let p = job.details?.liveProgress?.percent { return "Downloading \(Int(p))%" }
            return "Downloading"
        case "imported": return "In your library"
        case "searching": return "Searching"
        case "importing": return "Importing"
        case "download_complete_waiting_for_folder": return "Waiting for download folder"
        case "monitoring": return "Monitoring download"
        case "requested", "queued", "queued_unconfirmed": return "Queued"
        case "retry_requested": return "Retry requested"
        case "recovery_started": return "Recovering download"
        case "source_switching", "skip_requested": return "Switching source"
        case "destination_exists": return "Already in your library folder; nothing was copied"
        case "download_complete_move_failed": return "Could not move download into your library"
        case "download_failed": return "Download failed"
        case "no_matches": return "No source found"
        case "settings_required": return "Download service not set up"
        case "queue_failed", "slskd_error": return "Download service error"
        case "monitor_error", "monitor_timeout": return "Download monitor error"
        case "monitor_recovery_failed", "recovery_unavailable": return "Could not recover download"
        case "source_switch_failed": return "Could not switch source"
        case "review_required": return "Needs review"
        case "queue_uncertain": return "Queue status uncertain"
        case "dismissed": return "Dismissed"
        default:
            let words = job.status.replacingOccurrences(of: "_", with: " ")
            return words.prefix(1).uppercased() + words.dropFirst()
        }
    }

    public func buttonLabel(for a: AlbumItem, song: String? = nil) -> String {
        switch state(for: a, song: song) {
        case .idle: "Get"
        case .pending: "Getting…"
        case .requested: "Requested"
        case .failed: "Retry"
        }
    }

    public func canGet(_ a: AlbumItem, song: String? = nil) -> Bool {
        guard !a.acquisitionRestricted else { return false }
        return switch state(for: a, song: song) { case .idle, .failed: true; case .pending, .requested: false }
    }

    /// Words for VoiceOver and the tooltip: what happened, including the server's own message.
    public func detail(for a: AlbumItem, song: String? = nil) -> String {
        switch state(for: a, song: song) {
        case .idle: ""
        case .pending: "Asking the Librarian"
        case .requested(let m), .failed(let m): m
        }
    }

    /// Label, enabled state, and tooltip for the album banner button on a partly owned album.
    public func missingSongsButton(for a: AlbumItem, missingTracks: [TrackItem]) -> (label: String, enabled: Bool, detail: String)? {
        guard !a.acquisitionRestricted, !missingTracks.isEmpty else { return nil }
        if missingTracks.count == 1, let only = missingTracks.first {
            let base = buttonLabel(for: a, song: only.title)
            return (base == "Get" ? "Get missing track" : base, canGet(a, song: only.title), detail(for: a, song: only.title))
        }
        let states = missingTracks.map { state(for: a, song: $0.title) }
        let gettableCount = states.filter { if case .idle = $0 { return true }; if case .failed = $0 { return true }; return false }.count
        if gettableCount > 0 {
            let allFailed = states.allSatisfy { if case .failed = $0 { return true }; return false }
            let label: String
            if allFailed {
                label = gettableCount == 1 ? "Retry missing track" : "Retry \(gettableCount) missing tracks"
            } else {
                label = gettableCount == 1 ? "Get missing track" : "Get \(gettableCount) missing tracks"
            }
            let detail = allFailed
                ? (states.compactMap { if case .failed(let m) = $0 { return m }; return nil }.first ?? "Retry the remaining tracks")
                : "Download the remaining \(gettableCount) \(gettableCount == 1 ? "track" : "tracks") into this album"
            return (label, true, detail)
        }
        let anyPending = states.contains { if case .pending = $0 { return true }; return false }
        let detail = states.compactMap {
            switch $0 { case .pending: return "Asking the Librarian"; case .requested(let m): return m; default: return nil }
        }.first ?? "Requested"
        return (anyPending ? "Getting…" : "Requested", false, detail)
    }

    public var activeCount: Int { jobs.filter { $0.phase == .working || $0.phase == .queued }.count }

    /// The pipeline dock: what is moving, what waits, what arrived, how many failed.
    public var tickerText: String {
        guard !visibleJobs.isEmpty else { return "Pipeline: no downloads in progress" }
        var parts: [String] = []
        if let j = visibleJobs.first(where: { $0.phase == .working }) { parts.append("▶ \(Self.statusText(j)): \(j.title)") }
        if let j = visibleJobs.first(where: { $0.phase == .queued }) { parts.append("Queued: \(j.title)") }
        if let j = visibleJobs.filter({ $0.phase == .imported }).max(by: { ($0.updatedAt ?? 0) < ($1.updatedAt ?? 0) }) { parts.append("Imported: \(j.title)") }
        let failed = visibleJobs.filter { $0.phase == .failed }.count
        parts.append("Failed: " + (failed == 0 ? "none" : String(failed)))
        return parts.joined(separator: "  ■  ")
    }

    // MARK: Get

    public func get(_ a: AlbumItem) async {
        guard !a.acquisitionRestricted else { return }
        await request(key: Self.key(a)) { l in
            try await l.acquire(artist: a.artist, album: a.title, metadata: Self.getMetadata(a))
        }
    }

    public func getSong(_ a: AlbumItem, title: String, trackNumber: Int?) async {
        guard !a.acquisitionRestricted else { return }
        await request(key: Self.key(artist: a.artist, title: "\(title)|\(a.title)")) { l in
            try await l.acquireTrack(artist: a.artist, album: a.title, title: title, trackNumber: trackNumber,
                                     year: a.year > 0 ? a.year : nil, metadata: Self.getMetadata(a))
        }
    }

    private func request(key: String, _ call: (LibrarianClient) async throws -> AcquireResult) async {
        guard let librarian else {
            getStates[key] = .failed("Not connected to the Librarian. Check Settings.")
            return
        }
        getStates[key] = .pending
        do {
            let r = try await call(librarian)
            if r.ok { getStates[key] = .requested(r.message ?? "Requested") }
            else { getStates[key] = .failed(r.message ?? Self.refusal(r.status)) }
        } catch let e as DiscairError {
            getStates[key] = .failed(Self.text(e))
        } catch {
            getStates[key] = .failed(ErrorMapping.map(error).summary)
        }
        await refresh()
    }

    static func refusal(_ status: String?) -> String {
        switch status {
        case "settings_required": "The Librarian's download service is not set up."
        case "no_matches": "No source was found."
        default: "The Librarian did not start the download."
        }
    }

    static func text(_ e: DiscairError) -> String {
        if case .server(_, let m?) = e { return m }
        if case .unauthorised(let m?) = e { return m }
        return e.summary
    }

    static func metadata(_ a: AlbumItem) -> [String: String] {
        var m = ["source": "discair-macos"]
        if a.year > 0 { m["year"] = String(a.year) }
        return m
    }

    /// The metadata a Get sends: `metadata(_:)` plus the album's release group when it is known, so the Downloads row can show
    /// its covers (docs/archive/completed/artwork.md, idea 13). Feedback keeps the plain metadata.
    static func getMetadata(_ a: AlbumItem) -> [String: String] {
        var m = metadata(a)
        if let rgid = artworkGroupID(a.releaseGroupMBID) { m["release_group_mbid"] = rgid }
        return m
    }

    // MARK: Save, Not for me, Never suggest

    public func save(_ a: AlbumItem) async {
        guard let librarian else { notice = "Not connected to the Librarian. Check Settings."; return }
        do { try await librarian.feedback(artist: a.artist, album: a.title, action: .save, metadata: Self.metadata(a)); saved.insert(Self.key(a)) }
        catch let e as DiscairError { notice = "Could not save: " + Self.text(e) }
        catch { notice = "Could not save." }
    }

    /// Hides the album at once and sends the dismissal after the Undo window. Another dismissal inside the window
    /// sends the first one now.
    public func notForMe(_ a: AlbumItem) {
        guard librarian != nil else { notice = "Not connected to the Librarian. Check Settings."; return }
        if let p = pending { commitTask?.cancel(); Task { await self.send(.dismiss, p) } }
        dismissed.insert(Self.key(a))
        let p = PendingDismissal(artist: a.artist, title: a.title, album: a)
        pending = p
        commitTask = Task { [weak self, undoWindow] in
            try? await Task.sleep(for: undoWindow)
            guard !Task.isCancelled else { return }
            await self?.commit(p)
        }
    }

    public func undo() {
        guard let p = pending else { return }
        commitTask?.cancel()
        dismissed.remove(Self.key(p.album))
        pending = nil
    }

    /// Sends the dismissal now and also tells the Librarian never to suggest this artist.
    public func neverSuggest() async {
        guard let p = pending else { return }
        commitTask?.cancel()
        pending = nil
        dismissedArtists.insert(p.artist.lowercased())
        guard let librarian else { return }
        do { try await librarian.feedback(artist: p.artist, album: p.title, action: .dismissArtist, metadata: Self.metadata(p.album)) }
        catch {
            dismissedArtists.remove(p.artist.lowercased())
            notice = "Could not hide this artist: " + ((error as? DiscairError).map(Self.text) ?? "try again.")
        }
    }

    /// Sends a waiting dismissal now (used when the app quits).
    public func flush() async {
        guard let p = pending else { return }
        commitTask?.cancel()
        await commit(p)
    }

    private func commit(_ p: PendingDismissal) async {
        guard pending == p else { return }
        pending = nil
        await send(.dismiss, p)
    }

    private func send(_ action: FeedbackAction, _ p: PendingDismissal) async {
        guard let librarian else { return }
        do { try await librarian.feedback(artist: p.artist, album: p.title, action: action, metadata: Self.metadata(p.album)) }
        catch {
            dismissed.remove(Self.key(p.album))   // the server did not take it, so the album comes back
            notice = "Could not dismiss \(p.title): " + ((error as? DiscairError).map(Self.text) ?? "try again.")
        }
    }

    public func clearNotice() { notice = nil }
    /// Shows a one-line failure in the window's notice until it is closed (for actions that are not Gets, such as Home's).
    public func report(_ message: String) { notice = message }

    // MARK: Jobs

    public func refresh() async {
        guard let librarian else { return }
        guard let list = try? await librarian.acquisitions() else { return }
        jobs = list
        // Always run the detector so its picture of the jobs stays current, even while notifications are off.
        let finished = detector.events(for: list)
        finished.forEach(post)
        if notifiesWhenFinished, let notifier { finished.forEach(notifier.deliver) }
        if finished.contains(where: { $0.outcome == .imported }) { await onImported() }
    }

    // MARK: Downloads screen

    /// Screenshot tests and previews show sample jobs without a server.
    func showJobs(_ list: [Acquisition]) { jobs = list }

    /// Jobs not cleared from the screen.
    public var visibleJobs: [Acquisition] {
        jobs.filter { j in clearedJobs[j.id].map { $0 != (j.updatedAt ?? 0) } ?? true }
    }

    /// Newest activity first within each group: moving, waiting, failed, then what arrived.
    public var sortedJobs: [Acquisition] {
        func rank(_ j: Acquisition) -> Int {
            switch j.phase { case .working: 0; case .queued: 1; case .failed: 2; case .other: 3; case .imported: 4 }
        }
        return visibleJobs.sorted { a, b in
            rank(a) != rank(b) ? rank(a) < rank(b) : (a.updatedAt ?? 0) > (b.updatedAt ?? 0)
        }
    }

    public var importedCount: Int { visibleJobs.filter { $0.phase == .imported }.count }

    /// Words for the job's state, with the percent when the server reports one.
    public func statusLine(_ j: Acquisition) -> String { Self.statusText(j) }

    /// "3 of 11 tracks · 1.2 MB/s" when the server sends progress; empty otherwise.
    public func progressLine(_ j: Acquisition) -> String {
        guard let p = j.details?.liveProgress, p.available else { return "" }
        var parts: [String] = []
        if let done = p.completedTracks, let total = p.totalTracks, total > 0 { parts.append("\(done) of \(total) tracks") }
        if let s = p.speedBytesPerSecond, s > 0 {
            parts.append(ByteCountFormatter.string(fromByteCount: Int64(s), countStyle: .file) + "/s")
        }
        return parts.joined(separator: " · ")
    }

    /// 0...1 when the server reports a percent for a job that is downloading.
    public func fraction(_ j: Acquisition) -> Double? {
        guard j.status == "downloading", let p = j.details?.liveProgress?.percent else { return nil }
        return min(max(p / 100, 0), 1)
    }

    /// Retry is offered for the failed states the web offers it for.
    public func canRetry(_ j: Acquisition) -> Bool { j.phase == .failed }
    /// A source can only be skipped while the job is downloading (the server answers 409 otherwise).
    public func canSkip(_ j: Acquisition) -> Bool { j.status == "downloading" }

    public func retry(_ j: Acquisition) async {
        guard let librarian else { notice = "Not connected to the Librarian. Check Settings."; return }
        do {
            let r: AcquireResult
            var retryMetadata = ["source": "discair-macos"]
            if let rgid = j.details?.releaseGroupMBID { retryMetadata["release_group_mbid"] = rgid }
            if j.isSong, let title = j.details?.trackTitle {
                r = try await librarian.acquireTrack(artist: j.artist, album: j.details?.albumName ?? j.album, title: title,
                                                     metadata: retryMetadata)
            } else {
                r = try await librarian.acquire(artist: j.artist, album: j.album, metadata: retryMetadata)
            }
            if !r.ok { notice = r.message ?? Self.refusal(r.status) }
        } catch let e as DiscairError { notice = "Could not retry \(j.title): " + Self.text(e) }
        catch { notice = "Could not retry \(j.title)." }
        await refresh()
    }

    public func skipSource(_ j: Acquisition) async {
        guard let librarian else { notice = "Not connected to the Librarian. Check Settings."; return }
        do { try await librarian.skipSource(artist: j.artist, album: j.album) }
        catch let e as DiscairError { notice = "Could not switch source: " + Self.text(e) }
        catch { notice = "Could not switch source." }
        await refresh()
    }

    public func trackCandidates(for j: Acquisition, trackId: String) async -> [TrackCandidate] {
        guard let librarian else { return [] }
        do { return try await librarian.trackCandidates(artist: j.artist, album: j.album, trackId: trackId) }
        catch { return [] }
    }

    public func swapTrackSource(_ j: Acquisition, trackId: String, candidate: TrackCandidate? = nil) async {
        guard let librarian else { notice = "Not connected to the Librarian. Check Settings."; return }
        do {
            try await librarian.swapTrackSource(
                artist: j.artist, album: j.album, trackId: trackId,
                username: candidate?.username, filename: candidate?.filename, size: candidate?.size
            )
        } catch let e as DiscairError { notice = "Could not swap track source: " + Self.text(e) }
        catch { notice = "Could not swap track source." }
        await refresh()
    }

    public func retryTrack(_ j: Acquisition, trackId: String) async {
        guard let librarian else { notice = "Not connected to the Librarian. Check Settings."; return }
        do { try await librarian.retryTrack(artist: j.artist, album: j.album, trackId: trackId) }
        catch let e as DiscairError { notice = "Could not retry track: " + Self.text(e) }
        catch { notice = "Could not retry track." }
        await refresh()
    }

    public func skipTrack(_ j: Acquisition, trackId: String) async {
        guard let librarian else { notice = "Not connected to the Librarian. Check Settings."; return }
        do { try await librarian.skipTrack(artist: j.artist, album: j.album, trackId: trackId) }
        catch let e as DiscairError { notice = "Could not skip track: " + Self.text(e) }
        catch { notice = "Could not skip track." }
        await refresh()
    }

    public func setAutoSwitch(_ enabled: Bool) async {
        autoSwitchEnabled = enabled
        guard let librarian else { return }
        do { try await librarian.setAutoSwitch(enabled: enabled) }
        catch let e as DiscairError { notice = "Could not update auto-switch: " + Self.text(e) }
        catch { notice = "Could not update auto-switch." }
    }

    /// Removes the card from the Downloads screen. Nothing is sent to the server and no files are deleted.
    public func dismiss(_ j: Acquisition) {
        clearedJobs[j.id] = j.updatedAt ?? 0
        saveCleared()
    }

    /// Clears every imported card the same way.
    public func dismissImported() {
        for j in visibleJobs where j.phase == .imported { clearedJobs[j.id] = j.updatedAt ?? 0 }
        saveCleared()
    }

    private func saveCleared() {
        let live = Set(jobs.map(\.id))
        if !live.isEmpty { clearedJobs = clearedJobs.filter { live.contains($0.key) } }   // forget jobs the server dropped
        defaults.set(clearedJobs, forKey: Self.clearedKey)
    }
}

/// `DiscairActions` backed by the model; the app uses it once a session exists.
@MainActor
public final class AcquisitionActions: DiscairActions {
    private let model: AcquisitionModel
    /// Set by `AppState`, which owns the player.
    public var onPlay: (AlbumItem) -> Void = { _ in }
    public var onResume: () -> Void = {}
    public init(_ model: AcquisitionModel) { self.model = model }
    public func play(album: AlbumItem) { onPlay(album) }
    public func get(album: AlbumItem) { Task { await model.get(album) } }
    public func getSong(album: AlbumItem, title: String, trackNumber: Int?) { Task { await model.getSong(album, title: title, trackNumber: trackNumber) } }
    public func save(album: AlbumItem) { Task { await model.save(album) } }
    public func notForMe(album: AlbumItem) { model.notForMe(album) }
    public func resume() { onResume() }
}
