#if DEBUG
import Foundation
import PulseCore
import PulseKit

/// Fills an empty simulator with example data for screenshots. Debug builds
/// only, and only when launched with `-demoTab today|gym|challenges|account`.
/// Never writes to Apple Health.
@MainActor
enum DemoMode {
    static func prepareIfRequested() async {
        guard let raw = UserDefaults.standard.string(forKey: "demoTab"), let tab = AppTab(rawValue: raw) else { return }
        let services = AppServices.shared
        let cal = services.calendar
        let today = DayKey.today(cal)

        var rows: [DailyAggregate] = []
        for ago in 0...45 {
            let wave = sin(Double(ago) * 1.3), recent = ago <= 7
            func add(_ id: MetricID, _ v: Double) {
                rows.append(DailyAggregate(metric: id, day: today.addingDays(-ago), sum: v, average: v, latest: v, count: 1))
            }
            add(.steps, ago == 0 ? 6842 : (recent ? 8400 : 8950) + wave * 1200)
            add(.exerciseTime, ago == 0 ? 32 : (recent ? 41 : 36) + wave * 8)
            add(.activeEnergy, ago == 0 ? 412 : 560 + wave * 80)
            add(.restingHeartRate, (recent ? 52 : 55) + wave)
            add(.hrv, (recent ? 68 : 62) + wave * 4)
            add(.sleep, (recent ? 451 : 433) + wave * 20)
            add(.heartRate, 64 + wave * 3)
            add(.bodyMass, 82.5 + Double(ago) * 0.02)
        }
        try? await services.store.upsert(rows)

        var sleep: [Sample] = []
        for ago in 0...10 {
            var t = today.addingDays(-ago).date(cal).addingTimeInterval(-62 * 60)
            for (i, part) in [(SleepStage.core, 80.0), (.deep, 50), (.rem, 40), (.awake, 18), (.core, 110), (.deep, 34), (.rem, 68), (.core, 62)].enumerated() {
                let end = t.addingTimeInterval(part.1 * 60)
                sleep.append(Sample(id: "demo-\(ago)-\(i)", type: .sleep, value: Double(part.0.rawValue), unit: .stageCode, start: t, end: end,
                                    source: SourceRef(bundleId: "com.apple.health.demo", name: "Apple Watch")))
                t = end
            }
        }
        try? await services.store.upsert(sleep)

        if !GymStore.shared.hasSamples { GymStore.shared.loadSampleWeek() }
        services.friends.displayName = "Alex"
        await services.refreshScores(force: true)
        services.todayScores[.strain] = ScoreResult(kind: .strain, day: today, value: 11.4)
        services.todayScores[.energy] = ScoreResult(kind: .energy, day: today, value: 64)
        await services.refreshConsistency()
        Profile.shared.startTab = tab
        Profile.shared.acceptedTermsVersion = Profile.currentTermsVersion
        Profile.shared.setupComplete = true
        services.ingestionStatus.dataChanged(minInterval: 0)
    }
}
#endif
