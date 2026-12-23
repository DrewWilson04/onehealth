import SwiftUI
import Observation
import PulseCore
import PulseKit

/// Weekly and monthly challenges from the app itself. Counted on this device only.
@MainActor @Observable
final class AppChallengesModel {
    struct Row: Identifiable {
        let challenge: AppChallenge
        let value: Double
        var isDone: Bool { value >= challenge.target }
        var id: String { challenge.id }
    }

    private(set) var rows: [Row] = []
    private(set) var lastWeekDone = 0
    private(set) var lastWeekTotal = 0

    func load(services: AppServices) async {
        let cal = services.calendar
        let today = DayKey.today(cal)
        let lastWeek = AppChallenges.weekly(today.addingDays(-7))
        let current = AppChallenges.weekly(today) + [AppChallenges.monthly(today)]
        let from = (lastWeek + current).map(\.start).min() ?? today

        func days(_ id: MetricID) async -> [DayKey: Double] {
            guard let m = MetricRegistry.type(id) else { return [:] }
            let list = (try? await services.store.aggregates(id, period: .day, from: from, to: today)) ?? []
            var out: [DayKey: Double] = [:]
            for r in list where !r.isEstimated { out[r.day] = r.value(for: m.dailyStatistic) }
            return out
        }
        var i = AppChallenge.Inputs()
        i.steps = await days(.steps)
        i.exerciseMinutes = await days(.exerciseTime)
        i.flights = await days(.flightsClimbed)
        i.distanceMeters = await days(.distanceWalkingRunning)
        i.sleepMinutes = await days(.sleep)
        await GymStore.shared.refresh(services: services)
        for w in GymStore.shared.workouts where !w.isSample {
            let d = DayKey(w.date, calendar: cal)
            i.workouts[d, default: 0] += 1
            i.muscleGroups[d, default: []].formUnion(w.strength.compactMap(\.muscles.first?.group))
        }
        guard !Task.isCancelled else { return }
        rows = current.map { Row(challenge: $0, value: $0.value(i)) }
        lastWeekDone = lastWeek.filter { $0.isDone(i) }.count
        lastWeekTotal = lastWeek.count
    }
}

struct AppChallengesSection: View {
    let model: AppChallengesModel
    let today: DayKey

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 12) { ForEach(model.rows) { card($0) } }
            Text((model.lastWeekDone > 0 ? "Last week you finished \(model.lastWeekDone) of \(model.lastWeekTotal). " : "") + "New ones start every Monday, and on the 1st of the month.")
                .font(.caption).foregroundStyle(Midnight.tertiary)
        }
    }

    private func card(_ r: AppChallengesModel.Row) -> some View {
        let c = r.challenge
        let left = DayKey.daysBetween(today, c.end)
        return MidnightCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: r.isDone ? "checkmark" : c.symbol).font(.headline)
                        .foregroundStyle(r.isDone ? Midnight.background : Midnight.accent)
                        .frame(width: 42, height: 42)
                        .background(r.isDone ? Midnight.accent : Midnight.track, in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(c.title).font(.headline).foregroundStyle(Midnight.text)
                        Text(c.detail).font(.subheadline).foregroundStyle(Midnight.secondary)
                    }
                    Spacer(minLength: 8)
                    Text(r.isDone ? "Done" : left == 0 ? "Last day" : "\(left) \(left == 1 ? "day" : "days") left")
                        .font(.footnote.weight(.semibold)).foregroundStyle(r.isDone ? Midnight.accent : Midnight.secondary)
                }
                ProgressBar(progress: min(1, r.value / c.target), color: Midnight.accent)
                Text(progress(r)).font(.footnote).foregroundStyle(Midnight.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func progress(_ r: AppChallengesModel.Row) -> String {
        func n(_ v: Double) -> String { Int(v.rounded(.down)).formatted() }
        let t = r.challenge.target
        switch r.challenge.measure {
        case .distanceMeters: return "\(GymFormat.distance(r.value)) of \(GymFormat.distance(t))"
        case .stepDays: return "\(n(r.value)) of \(n(t)) days"
        case .sleepNights: return "\(n(r.value)) of \(n(t)) nights"
        case .steps: return "\(n(r.value)) of \(n(t)) steps"
        case .exerciseMinutes: return "\(n(r.value)) of \(n(t)) minutes"
        case .flights: return "\(n(r.value)) of \(n(t)) flights"
        case .workouts: return "\(n(r.value)) of \(n(t)) workouts"
        case .muscleGroups: return "\(n(r.value)) of \(n(t)) groups"
        }
    }
}

/// A section whose header opens and closes it. Remembers its state.
struct CollapsibleSection<Trailing: View, Content: View>: View {
    let title: String
    let trailing: Trailing
    let content: Content
    @AppStorage private var open: Bool

    init(_ title: String, key: String, @ViewBuilder trailing: () -> Trailing, @ViewBuilder content: () -> Content) {
        self.title = title
        self.trailing = trailing()
        self.content = content()
        _open = AppStorage(wrappedValue: true, "section.\(key)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { withAnimation(.snappy(duration: 0.25)) { open.toggle() } } label: {
                    HStack(spacing: 8) {
                        Text(title).font(Midnight.display(20)).foregroundStyle(Midnight.text)
                        Image(systemName: "chevron.down").font(.footnote.weight(.bold)).foregroundStyle(Midnight.secondary)
                            .rotationEffect(.degrees(open ? 0 : -90))
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isHeader)
                .accessibilityValue(open ? "Expanded" : "Collapsed")
                Spacer()
                if open { trailing }
            }
            if open { content.transition(.opacity) }
        }
    }
}

extension CollapsibleSection where Trailing == EmptyView {
    init(_ title: String, key: String, @ViewBuilder content: () -> Content) {
        self.init(title, key: key, trailing: { EmptyView() }, content: content)
    }
}
