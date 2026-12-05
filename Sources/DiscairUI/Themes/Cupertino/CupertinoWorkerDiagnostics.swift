import DiscairLibrarian
import SwiftUI

/// Settings › Worker: full read-only diagnostics page backed by `/api/diagnostics/runtime`.
struct CupertinoWorkerDiagnostics: View {
    let state: AppState

    private var model: WorkerDiagnosticsModel { state.workerDiagnostics }

    var body: some View {
        VStack(alignment: .leading, spacing: CU.Space.m) {
            if case .failed(let message) = model.phase {
                HStack(spacing: CU.Space.s) {
                    CUNotice(kind: .danger, lead: "Worker diagnostics could not be read.", message: message)
                    Button("Try again") { Task { await model.load() } }
                        .buttonStyle(CapsuleButtonStyle(small: true))
                }
            }

            headerPanel
            schedulePanel
            providerTrafficPanel
            storeAndPrefetchPanel
        }
        .task {
            if model.phase == .idle {
                await model.load()
            }
        }
    }

    // MARK: Header & KPIs

    private var headerPanel: some View {
        CUPanel {
            VStack(alignment: .leading, spacing: CU.Space.m) {
                HStack(alignment: .center, spacing: CU.Space.m) {
                    VStack(alignment: .leading, spacing: CU.Space.xs) {
                        HStack(spacing: CU.Space.s) {
                            Text("Background Worker").cuRole(CU.Font.headline).foregroundStyle(CU.text)
                            statusBadge
                        }
                        Text("Snapshot saved \(model.snapshotAgeText) · Runs scheduled refreshes, knowledge enrichment, and playlist sync.")
                            .cuRole(CU.Font.callout)
                            .foregroundStyle(CU.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Button(model.phase == .loading ? "Refreshing…" : "Refresh") {
                        Task { await model.load() }
                    }
                    .buttonStyle(CapsuleButtonStyle(small: true))
                    .disabled(model.phase == .loading)
                    .accessibilityLabel("Refresh worker diagnostics")
                }

                Divider()

                HStack(spacing: CU.Space.m) {
                    kpiTile(label: "Uptime", value: model.uptimeText, detail: nil)
                    kpiTile(label: "Provider Calls", value: "\(model.totalProviderCalls)", detail: model.okRateText)
                    kpiTile(label: "Gate Wait", value: String(format: "%.1fs", model.totalGateWaitSeconds), detail: nil)
                    kpiTile(
                        label: "Store Locks",
                        value: "\(model.storeSummary.lockedOps)",
                        detail: model.storeSummary.slowOps > 0 ? "\(model.storeSummary.slowOps) slow" : "0 slow"
                    )
                }
            }
        }
    }

    private var statusBadge: some View {
        let color: Color = switch model.health {
        case .online: .green
        case .stale: .orange
        case .unavailable: CU.textSecondary
        }
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(model.health.label)
                .font(CU.Font.caption.weighted(.medium))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(color.opacity(0.12), in: Capsule())
    }

    private func kpiTile(label: String, value: String, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).cuRole(CU.Font.caption).foregroundStyle(CU.textSecondary)
            Text(value).cuRole(CU.Font.headline).monospacedDigit().foregroundStyle(CU.text).lineLimit(1)
            if let detail {
                Text(detail).cuRole(CU.Font.caption).foregroundStyle(CU.textSecondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Scheduled Jobs

    private var schedulePanel: some View {
        CUPanel("Scheduled Jobs") {
            let rows = model.scheduleRows
            if rows.isEmpty {
                Text(model.phase == .loading ? "Reading scheduled jobs…" : "No scheduled job runs recorded yet.")
                    .cuRole(CU.Font.callout)
                    .foregroundStyle(CU.textSecondary)
                    .padding(.vertical, CU.Space.s)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        if index > 0 { Divider() }
                        HStack(spacing: CU.Space.m) {
                            Text(row.id)
                                .font(.system(.callout, design: .monospaced))
                                .foregroundStyle(CU.text)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .lineLimit(1)
                            Text(row.lane)
                                .cuRole(CU.Font.caption)
                                .foregroundStyle(CU.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(CU.textSecondary.opacity(0.1), in: Capsule())
                            Text(model.relativeTimeText(for: row.lastRun))
                                .cuRole(CU.Font.callout)
                                .monospacedDigit()
                                .foregroundStyle(CU.textSecondary)
                                .frame(minWidth: 84, alignment: .trailing)
                        }
                        .padding(.vertical, CU.Space.s)
                    }
                }
            }
        }
    }

    // MARK: Provider Traffic & Gate Waits

    private var providerTrafficPanel: some View {
        CUPanel("Provider Traffic & Gate Waits") {
            let rows = model.providerRows
            if rows.isEmpty {
                Text(model.phase == .loading ? "Reading provider counters…" : "No provider requests recorded in the current worker snapshot.")
                    .cuRole(CU.Font.callout)
                    .foregroundStyle(CU.textSecondary)
                    .padding(.vertical, CU.Space.s)
            } else {
                let maxCount = max(1, rows.map(\.count).max() ?? 1)
                VStack(alignment: .leading, spacing: CU.Space.s) {
                    ForEach(rows) { row in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: CU.Space.s) {
                                Text(row.id)
                                    .font(.system(.callout, design: .monospaced))
                                    .foregroundStyle(CU.text)
                                Spacer()
                                Text(providerDetail(row))
                                    .cuRole(CU.Font.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(CU.textSecondary)
                            }
                            GeometryReader { geo in
                                let fraction = CGFloat(row.count) / CGFloat(maxCount)
                                ZStack(alignment: .leading) {
                                    Capsule().fill(CU.textSecondary.opacity(0.14))
                                    Capsule().fill(CU.accent).frame(width: max(4, geo.size.width * fraction))
                                }
                            }
                            .frame(height: 5)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
    }

    private func providerDetail(_ row: WorkerDiagnosticsModel.ProviderRow) -> String {
        var parts = ["\(row.okCount) ok"]
        if row.notFoundCount > 0 { parts.append("\(row.notFoundCount) not_found") }
        if row.rateLimitedCount > 0 { parts.append("\(row.rateLimitedCount) rate_limited") }
        if row.timeoutCount > 0 { parts.append("\(row.timeoutCount) timeout") }
        if row.errorCount > 0 { parts.append("\(row.errorCount) error") }
        if row.gateWaitSeconds > 0 { parts.append(String(format: "%.1fs gate wait", row.gateWaitSeconds)) }
        if row.gateRefused > 0 { parts.append("\(row.gateRefused) refused") }
        return parts.joined(separator: " · ")
    }

    // MARK: SQLite Store & Prefetch

    private var storeAndPrefetchPanel: some View {
        CUPanel("SQLite Store & Prefetch") {
            let store = model.storeSummary
            let prefetch = model.prefetchRows
            VStack(spacing: 0) {
                metricRow("Store operations", value: "\(store.totalOps) (avg \(String(format: "%.1f", store.averageMs)) ms)")
                Divider()
                metricRow("Slow operations (>250 ms)", value: "\(store.slowOps)")
                Divider()
                metricRow("Lock contentions", value: "\(store.lockedOps)")
                if !prefetch.isEmpty {
                    ForEach(prefetch, id: \.key) { item in
                        Divider()
                        metricRow("Prefetch · \(item.key)", value: "\(item.value)")
                    }
                }
            }
        }
    }

    private func metricRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label).cuRole(CU.Font.callout).foregroundStyle(CU.textSecondary)
            Spacer()
            Text(value).font(.system(.callout, design: .monospaced)).foregroundStyle(CU.text)
        }
        .padding(.vertical, CU.Space.s)
    }
}
