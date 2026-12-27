import SwiftUI
import PulseCore
import PulseKit

/// Today has two sides, picked with the bar under the title. The streak
/// is a circle by the title. Overview: readiness, suggestions, last night, key numbers and trends. Nutrition: food
/// and drink against the user's goals.
struct TodayView: View {
    enum Page: String, CaseIterable, Identifiable {
        case overview, nutrition
        var id: Self { self }
        var title: String { rawValue.capitalized }
    }

    @State var page = Page.overview
    @Environment(AppServices.self) private var services
    @Environment(IngestionStatus.self) private var status
    @Environment(SettingsStore.self) private var settings
    @State private var model = TodayModel()
    @Environment(\.isActiveTab) private var isActive
    @State private var editingTiles = false
    @State private var gym = GymStore.shared
    @State private var addingDetails = false
    @State private var group: MuscleGroup?
    @State private var logging: LogRequest?
    @State private var nextLog: LogRequest?

    private var tiles: [GlanceTile] { Profile.shared.tiles }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 16) {
                    versionLabel
                    ScreenTitle(title: "Today") {
                        HStack(spacing: 10) {
                            StreakCircle(streak: services.consistency)
                            if !gym.needingDetails.isEmpty { detailsButton }
                        }
                    }
                    PageBar(pages: Page.allCases, selection: $page) { $0.title }
                }
                switch page {
                case .overview: overview
                case .nutrition: NutritionPage()
                }
            }
            .padding(20)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .midnightScreen()
        .refreshable {
            await services.ingestion.refreshAll()
            await model.load(services: services, tiles: tiles)
        }
        .loadWhenActive("\(status.dataRevision)-\(settings.revision)-\(gym.revision)-\(tiles.map(\.rawValue))") {
            await model.load(services: services, tiles: tiles)
        }
        .task(id: isActive) {
            while isActive, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))
                if !Task.isCancelled { await services.refreshStaleScores() }
            }
        }
        .sheet(isPresented: $editingTiles) { NavigationStack { TilesSettingsView(isSheet: true) } }
        .sheet(isPresented: $addingDetails) { AddDetailsView() }
        .sheet(item: $group, onDismiss: { logging = nextLog; nextLog = nil }) { g in
            MuscleGroupSheet(group: g) {
                nextLog = LogRequest(hint: g)
                group = nil
            }
            .presentationDetents([.medium, .large])
            .presentationBackground(Midnight.sheet)
        }
        .sheet(item: $logging) { LogAnythingView(request: $0) }
    }

    /// Counts up with every install, so it's clear which build is on the phone.
    private var versionLabel: some View {
        Text("New version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")")
            .font(.caption2).foregroundStyle(Midnight.secondary)
            .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var overview: some View {
        if status.isBackfilling || status.phase == .paused { BackfillBanner() }
        if model.loaded && !model.hasAnyData && !status.isBackfilling {
            noData
        } else {
            overall
            if !model.advice.isEmpty { suggestions }
            if let night = model.lastNight { lastNight(night) }
            glance
            trending
            Text("Scores and suggestions are estimates for general fitness, not medical advice.")
                .font(.caption).foregroundStyle(Midnight.tertiary)
        }
    }

    /// Workouts from Garmin, the Watch or other apps that could use details.
    private var detailsButton: some View {
        let n = gym.needingDetails.count
        return Button { addingDetails = true } label: {
            Image(systemName: "dumbbell.fill").font(.headline).foregroundStyle(Midnight.text)
                .frame(width: 44, height: 44)
                .background(Midnight.card, in: Circle())
                .overlay(Circle().strokeBorder(Midnight.cardBorder, lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    Text("\(n)").font(.caption2.weight(.heavy)).foregroundStyle(Midnight.background)
                        .frame(minWidth: 18, minHeight: 18).background(Midnight.accent, in: Capsule())
                        .offset(x: 3, y: -3)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add details to \(n) \(n == 1 ? "workout" : "workouts")")
    }

    private var noData: some View {
        MidnightCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("No health data yet").font(.headline).foregroundStyle(Midnight.text)
                Text("If you use an iPhone or Apple Watch, check that \(PulseKitConfig.appName) can read Apple Health. New data shows up here on its own.")
                    .font(.subheadline).foregroundStyle(Midnight.secondary)
                NavigationLink("Check permissions") { PermissionsView() }.buttonStyle(PillButtonStyle())
            }
        }
    }

    // MARK: Overall

    private var overall: some View {
        let readiness = services.todayScores[.readiness]
        return MidnightCard(radius: 28, padding: 20) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 20) {
                    NavigationLink { ScoreDetailView(kind: .readiness) } label: {
                        ZStack {
                            ScoreRing(progress: (readiness?.value ?? 0) / 100, color: Midnight.accent, lineWidth: 14)
                            VStack(spacing: 2) {
                                Text(readiness?.value.map { "\(Int($0.rounded()))" } ?? "—")
                                    .font(Midnight.display(48)).tracking(-1.5).foregroundStyle(Midnight.text)
                                Text("Readiness").font(.caption.weight(.semibold)).foregroundStyle(Midnight.secondary)
                            }
                        }
                        .frame(width: 148, height: 148)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    VStack(alignment: .leading, spacing: 14) {
                        mini(.sleep, "Sleep", Midnight.sleep, max: 100)
                        mini(.strain, "Strain", Midnight.strain, max: 21)
                        mini(.energy, "Energy", Midnight.energy, max: 100)
                    }
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(headline(readiness)).font(Midnight.display(22)).foregroundStyle(Midnight.text)
                    Text(explanation(readiness)).font(.subheadline).foregroundStyle(Midnight.secondary)
                }
            }
        }
    }

    private func mini(_ kind: ScoreKind, _ name: String, _ color: Color, max: Double) -> some View {
        let v = services.todayScores[kind]?.value
        return NavigationLink { ScoreDetailView(kind: kind) } label: {
            HStack(spacing: 10) {
                ScoreRing(progress: (v ?? 0) / max, color: color, lineWidth: 5).frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 0) {
                    Text(v.map { $0.formatted(.number.precision(.fractionLength(kind == .strain ? 1 : 0))) } ?? "—")
                        .font(Midnight.display(20)).foregroundStyle(Midnight.text)
                    Text(name).font(.caption).foregroundStyle(Midnight.secondary)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func headline(_ r: ScoreResult?) -> String {
        guard let v = r?.value else { return "Building your baseline" }
        switch v {
        case ..<34: return "Take it slow"
        case ..<67: return "Steady day"
        case ..<85: return "Ready to train"
        default: return "Primed to push"
        }
    }

    private func explanation(_ r: ScoreResult?) -> String {
        guard let r, r.value != nil else {
            return r?.reason ?? "Wear your watch to sleep for about 10 nights and your readiness score appears here."
        }
        var parts: [String] = []
        if let hrv = r.components.first(where: { $0.name == "HRV" }), let raw = hrv.raw, let base = hrv.baseline, base > 0 {
            let pct = Int(((raw - base) / base * 100).rounded())
            parts.append(abs(pct) < 3 ? "HRV is right at your baseline" : "HRV is \(abs(pct))% \(pct > 0 ? "above" : "below") your baseline")
        }
        if let rhr = r.components.first(where: { $0.name == "Resting HR" }), let raw = rhr.raw, let base = rhr.baseline, parts.isEmpty {
            let d = Int((raw - base).rounded())
            parts.append(d == 0 ? "Resting heart rate is at your baseline" : "Resting heart rate is \(abs(d)) bpm \(d > 0 ? "above" : "below") your baseline")
        }
        if let n = model.lastNight { parts.append("you slept \(Fmt.duration(minutes: n.asleepMinutes))") }
        let s = parts.joined(separator: " and ")
        let morning = s.isEmpty ? r.label : s.prefix(1).uppercased() + s.dropFirst() + "."
        guard let start = r.extras["morning"], let now = r.value, start - now >= 3 else { return morning }
        let trained = (r.extras["training"] ?? 0) - (r.extras["refuel"] ?? 0), awake = r.extras["awake"] ?? 0
        let why = trained >= 2 && awake >= 2 ? "training and time awake" : trained > awake ? "training" : "time awake"
        return morning + " Down from \(Int(start.rounded())) this morning with \(why)."
    }

    // MARK: Suggestions

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("For you today")
            readyGroups
            MidnightCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(model.advice) { a in
                        if a.id != model.advice.first?.id { Divider().overlay(Midnight.divider).padding(.horizontal, 16) }
                        HStack(alignment: .top, spacing: 14) {
                            let (symbol, color) = Self.style(a.kind)
                            Image(systemName: symbol).font(.headline).foregroundStyle(color)
                                .frame(width: 38, height: 38)
                                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(a.title).font(.headline).foregroundStyle(Midnight.text)
                                Text(a.detail).font(.footnote).foregroundStyle(Midnight.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(16)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    /// What the gym log says is recovered. Hidden on days the advice is to rest.
    @ViewBuilder private var readyGroups: some View {
        let r = gym.recovery
        let ready = r.readyGroups()
        if !r.isEmpty, !model.advice.contains(where: { $0.kind == .rest && !ready.isEmpty }) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ready) { g in chip(g, RecoveryStatus.ready.color, "\(g.name) ready") }
                    if ready.count < MuscleGroup.allCases.count, let next = r.nextReady() {
                        chip(next.group, r.summary(next.group).status.color, "\(next.group.name) \(GymFormat.ready(next.date).lowercased())")
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    private func chip(_ g: MuscleGroup, _ color: Color, _ text: String) -> some View {
        Button { group = g } label: {
            HStack(spacing: 7) {
                StatusDot(color: color, size: 9)
                Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.text)
            }
            .padding(.horizontal, 14).frame(minHeight: 44)
            .background(Midnight.card, in: Capsule())
            .overlay(Capsule().strokeBorder(Midnight.cardBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private static func style(_ k: DailyAdvice.Kind) -> (String, Color) {
        switch k {
        case .train, .logWorkout: return ("dumbbell.fill", RecoveryStatus.ready.color)
        case .rest: return ("leaf.fill", Midnight.improving)
        case .walk: return ("figure.walk", Midnight.steps)
        case .stepsDone: return ("checkmark", Midnight.steps)
        case .bedtime: return ("moon.fill", Midnight.sleep)
        }
    }

    // MARK: Last night

    private func lastNight(_ n: SleepNight) -> some View {
        let stages: [(String, SleepStage, Color)] = [("Awake", .awake, Midnight.awake), ("REM", .rem, Midnight.rem),
                                                     ("Core", .core, Midnight.core), ("Deep", .deep, Midnight.deep)]
        func minutes(_ s: SleepStage) -> Double { s == .awake ? n.awakeMinutes : n.stageMinutes[s] ?? 0 }
        let total = max(1, stages.reduce(0) { $0 + minutes($1.1) })
        return NavigationLink { SleepDetailView() } label: {
            MidnightCard(padding: 20) {
                VStack(alignment: .leading, spacing: 16) {
                    SectionHeader(title: "Last night") {
                        if let s = services.todayScores[.sleep]?.value {
                            Text("Sleep \(Int(s.rounded()))").font(.footnote.weight(.bold)).foregroundStyle(Midnight.background)
                                .padding(.horizontal, 10).padding(.vertical, 5).background(Midnight.sleep, in: Capsule())
                        }
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(Fmt.duration(minutes: n.asleepMinutes)).font(Midnight.display(38)).tracking(-0.8).foregroundStyle(Midnight.text)
                        if let avg = model.averageSleep, abs(n.asleepMinutes - avg) >= 1 {
                            let d = n.asleepMinutes - avg
                            Text("\(d > 0 ? "+" : "−")\(Fmt.duration(minutes: abs(d))) vs average").font(.subheadline.weight(.semibold))
                                .foregroundStyle(d > 0 ? Midnight.improving : Midnight.declining)
                        }
                    }
                    if n.hasStages {
                        GeometryReader { geo in
                            HStack(spacing: 3) {
                                ForEach(stages, id: \.0) { s in
                                    RoundedRectangle(cornerRadius: 4).fill(s.2)
                                        .frame(width: max(0, (geo.size.width - 9) * minutes(s.1) / total))
                                }
                            }
                        }
                        .frame(height: 14)
                        .accessibilityHidden(true)
                        HStack(alignment: .top) {
                            ForEach(stages, id: \.0) { s in
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 5) {
                                        StatusDot(color: s.2, size: 8)
                                        Text(s.0).font(.caption).foregroundStyle(Midnight.secondary)
                                    }
                                    Text(Fmt.duration(minutes: minutes(s.1))).font(.subheadline.weight(.bold)).foregroundStyle(Midnight.text)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    Text("Asleep \(n.sleepOnset.formatted(date: .omitted, time: .shortened)), woke \(n.wakeTime.formatted(date: .omitted, time: .shortened))")
                        .font(.footnote).foregroundStyle(Midnight.secondary)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    // MARK: Tiles

    private var glance: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "At a glance") {
                Button("Edit") { editingTiles = true }.font(.subheadline.weight(.semibold))
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                ForEach(model.tiles) { t in
                    NavigationLink {
                        if let m = t.tile.metric.flatMap(MetricRegistry.type) { MetricDetailView(metric: m) } else { ScoreDetailView(kind: .energy) }
                    } label: { tile(t) }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func tile(_ t: TodayModel.Tile) -> some View {
        MidnightCard {
            VStack(alignment: .leading, spacing: 9) {
                Label(t.tile.title, systemImage: t.tile.symbol).font(.footnote.weight(.semibold)).foregroundStyle(t.tile.color)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Text(t.value).font(Midnight.display(26)).tracking(-0.5).foregroundStyle(Midnight.text)
                    .lineLimit(1).minimumScaleFactor(0.6)
                if let p = t.progress { ProgressBar(progress: p, color: t.tile.color) }
                Text(t.detail).font(.caption).foregroundStyle(Midnight.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(minHeight: 88, alignment: .topLeading)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Trends

    private var trending: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Trending", subtitle: "Last 7 days against the 30 before them")
            MidnightCard(padding: 0) {
                if model.trends.isEmpty {
                    Text("Trends appear once you have about a week of data.").font(.subheadline).foregroundStyle(Midnight.secondary).padding(16)
                }
                VStack(spacing: 0) {
                    ForEach(model.trends) { t in
                        if t.id != model.trends.first?.id { Divider().overlay(Midnight.divider).padding(.horizontal, 16) }
                        NavigationLink { MetricDetailView(metric: t.metric) } label: { TrendRow(trend: t) }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

private struct TrendRow: View {
    let trend: TodayModel.Trend

    var body: some View {
        let c = trend.comparison
        let dir = c.direction(higherIsBetter: trend.metric.higherIsBetter)
        let steady = abs(c.percentChange ?? 0) < 0.02
        let color = dir > 0 ? Midnight.improving : dir < 0 ? Midnight.declining : Midnight.secondary
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(trend.metric.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.text)
                Text("\(Fmt.value(c.current, metric: trend.metric)) average").font(.footnote).foregroundStyle(Midnight.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 4) {
                    if !steady { Image(systemName: (c.delta ?? 0) > 0 ? "arrow.up" : "arrow.down").font(.caption.weight(.bold)) }
                    Text(abs(c.percentChange ?? 0), format: .percent.precision(.fractionLength(0))).font(.subheadline.weight(.bold))
                }
                // Weight and similar have no "good" direction, so just say which way.
                Text(steady ? "Steady" : dir > 0 ? "Improving" : dir < 0 ? "Declining" : (c.delta ?? 0) > 0 ? "Up" : "Down").font(.caption)
            }
            .foregroundStyle(color)
        }
        .padding(16)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Pick and order the "At a glance" tiles.
struct TilesSettingsView: View {
    var isSheet = false
    @Environment(\.dismiss) private var dismiss
    @State private var profile = Profile.shared

    var body: some View {
        List {
            Section("Shown") {
                ForEach(profile.tiles) { Label($0.title, systemImage: $0.symbol) }
                    .onMove { profile.tiles.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { profile.tiles.remove(atOffsets: $0) }
            }
            Section("More") {
                ForEach(GlanceTile.allCases.filter { !profile.tiles.contains($0) }) { t in
                    Button { profile.tiles.append(t) } label: { Label("Add \(t.title.lowercased())", systemImage: "plus") }
                }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("At a glance")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if isSheet { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } } }
    }
}
