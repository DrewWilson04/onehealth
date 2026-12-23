import Foundation
import Observation
import PulseCore

/// Main-actor, observable ingestion state for the UI (backfill banner,
/// progress screen, "data changed" reloads).
@MainActor
@Observable
public final class IngestionStatus {
    public enum Phase: String, Sendable {
        case idle, authorizing, recent, history, complete, paused
    }

    public var phase: Phase = .idle
    /// 0...1 overall backfill progress.
    public var progress: Double = 0
    public var currentMetric: String?
    /// Oldest date ingested so far (for "History back to 2016" copy).
    public var oldestIngested: Date?
    public var lastError: String?
    /// Incremented whenever cached data changes; views observe it to reload.
    public var dataRevision: Int = 0
    public var lastSync: Date?

    @ObservationIgnored private var lastBump: Date = .distantPast
    @ObservationIgnored private var pendingBump: Task<Void, Never>?

    public init() {}

    /// Tells views to reload. Imports call this dozens of times a minute, so
    /// ticks are merged: the first one goes out right away, the rest at most
    /// once every `minInterval` seconds.
    public func dataChanged(minInterval: TimeInterval = 4) {
        guard pendingBump == nil else { return }
        let wait = minInterval - Date().timeIntervalSince(lastBump)
        guard wait > 0 else { bump(); return }
        pendingBump = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            self?.pendingBump = nil
            self?.bump()
        }
    }

    private func bump() {
        lastBump = Date()
        dataRevision += 1
    }

    public var isBackfilling: Bool { phase == .recent || phase == .history }
}
