import Foundation
import Observation
import UserNotifications
import PulseCore

/// Schedules the notifications the user chose. Everything is planned on the
/// phone a week ahead, and replanned when health data changes or the app opens.
@MainActor
@Observable
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()

    private(set) var level: NotificationLevel
    /// Minutes after midnight.
    var morning: Int { didSet { d.set(morning, forKey: "notify.morning"); replan() } }
    var evening: Int { didSet { d.set(evening, forKey: "notify.evening"); replan() } }
    /// iOS is set to block notifications from this app.
    private(set) var isBlocked = false

    @ObservationIgnored private let d = UserDefaults.standard
    @ObservationIgnored private let center = UNUserNotificationCenter.current()
    @ObservationIgnored private var name = ""
    @ObservationIgnored private var day: SummaryNumbers?
    @ObservationIgnored private var week: SummaryNumbers?
    @ObservationIgnored private var planned: [PlannedNotification]?
    @ObservationIgnored private var work: Task<Void, Never>?

    static let defaultMorning = 7 * 60 + 30, defaultEvening = 20 * 60 + 30

    private override init() {
        level = d.string(forKey: "notify.level").flatMap(NotificationLevel.init(rawValue:)) ?? .off
        morning = d.object(forKey: "notify.morning") as? Int ?? Self.defaultMorning
        evening = d.object(forKey: "notify.evening") as? Int ?? Self.defaultEvening
        super.init()
    }

    /// Asks iOS for permission the first time something other than Off is picked.
    func choose(_ new: NotificationLevel) async {
        if new != .off {
            let ok = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            isBlocked = !ok
            guard ok else { return }
        }
        level = new
        d.set(new.rawValue, forKey: "notify.level")
        replan()
    }

    /// Reads whether iOS allows notifications, which can change in Settings.
    func checkPermission() async {
        isBlocked = await center.notificationSettings().authorizationStatus == .denied
    }

    /// New numbers for the evening summary.
    func update(name: String, day: SummaryNumbers, week: SummaryNumbers) async {
        self.name = name
        self.day = day
        self.week = week
        replan()
        // In the background the app may be paused as soon as this returns.
        await work?.value
    }

    /// Off, back to the usual times, and nothing left waiting or on screen.
    func reset() {
        level = .off
        d.set(level.rawValue, forKey: "notify.level")
        morning = Self.defaultMorning
        evening = Self.defaultEvening
        (name, day, week) = ("", nil, nil)
        center.removeAllDeliveredNotifications()
    }

    /// One example, a few seconds from now.
    func sendSample() async {
        guard let p = plan(from: 0).first(where: { $0.kind == (level == .lots ? .nudge : .morning) }) else { return }
        try? await center.add(UNNotificationRequest(identifier: "sample", content: Self.content(p),
                                                    trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)))
    }

    private var seed: UInt64 {
        if let s = d.object(forKey: "notify.seed") as? Int { return UInt64(s) }
        let s = Int.random(in: 1..<1_000_000_000)
        d.set(s, forKey: "notify.seed")
        return UInt64(s)
    }

    private func plan(from minute: Int) -> [PlannedNotification] {
        NotificationPlan.make(level: level, today: DayKey.today(), nowMinute: minute, morning: morning, evening: evening,
                              name: name, seed: seed, day: day, week: week)
    }

    private func replan() {
        let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let new = plan(from: (now.hour ?? 0) * 60 + (now.minute ?? 0))
        guard new != planned else { return }
        planned = new
        let before = work
        work = Task {
            await before?.value
            let keep = Set(new.map(\.id))
            let gone = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("plan-") && !keep.contains($0) }
            center.removePendingNotificationRequests(withIdentifiers: gone)
            for p in new {
                // By the clock on the wall, so it follows the user's time zone.
                let at = DateComponents(year: p.day.year, month: p.day.month, day: p.day.day, hour: p.minute / 60, minute: p.minute % 60)
                do {
                    try await center.add(UNNotificationRequest(identifier: p.id, content: Self.content(p),
                                                               trigger: UNCalendarNotificationTrigger(dateMatching: at, repeats: false)))
                } catch { planned = nil }   // try again next time
            }
        }
    }

    private static func content(_ p: PlannedNotification) -> UNNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = p.title
        c.body = p.body
        c.sound = .default
        c.threadIdentifier = p.kind.rawValue
        return c
    }

    /// Shows them even while the app is open.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    #if DEBUG
    /// What iOS has waiting, for checking on a device with `-notifyCheck YES`.
    func waiting() async -> [String] {
        let s = await center.notificationSettings()
        return ["level \(level.rawValue), permission \(s.authorizationStatus.rawValue)"] + (await center.pendingNotificationRequests())
            .compactMap { r in ((r.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()).map { "\($0.formatted()) \(r.content.title): \(r.content.body)" } }.sorted()
    }
    #endif
}
