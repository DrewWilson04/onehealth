import SwiftUI
import PulseCore
import PulseKit

extension NotificationLevel {
    var title: String {
        switch self {
        case .off: return "Off"
        case .few: return "A few"
        case .lots: return "A lot"
        }
    }

    var detail: String {
        switch self {
        case .off: return "No notifications."
        case .few: return "2 a day: a morning boost and an evening summary."
        case .lots: return "6 a day: the same two, plus 4 bits of motivation at random times."
        }
    }

    var symbol: String {
        switch self {
        case .off: return "bell.slash.fill"
        case .few: return "bell.fill"
        case .lots: return "bell.badge.waveform.fill"
        }
    }
}

/// Off, a few or a lot. Used in Account and during setup.
struct NotificationLevelPicker: View {
    @Binding var selection: NotificationLevel

    var body: some View {
        VStack(spacing: 12) {
            ForEach(NotificationLevel.allCases) { l in
                let on = selection == l
                Button { selection = l } label: {
                    HStack(spacing: 14) {
                        Image(systemName: l.symbol).font(.headline).foregroundStyle(on ? Midnight.accent : Midnight.secondary).frame(width: 32)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(l.title).font(.headline).foregroundStyle(Midnight.text)
                            Text(l.detail).font(.subheadline).foregroundStyle(Midnight.secondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(on ? Midnight.accent : Midnight.tertiary)
                            .accessibilityHidden(true)
                    }
                    .multilineTextAlignment(.leading)
                    .padding(16)
                    .background(Midnight.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(on ? Midnight.accent : Midnight.cardBorder, lineWidth: on ? 2 : 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
    }
}

struct NotificationSettingsView: View {
    @State private var notifier = Notifier.shared
    @State private var sent = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                NotificationLevelPicker(selection: Binding(get: { notifier.level }, set: { l in Task { await notifier.choose(l) } }))
                if notifier.isBlocked {
                    MidnightCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Notifications are turned off for \(PulseKitConfig.appName) in iPhone Settings.").font(.subheadline).foregroundStyle(Midnight.text)
                            Button("Open Settings") {
                                if let u = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(u) }
                            }
                            .buttonStyle(PillButtonStyle(filled: true))
                        }
                    }
                }
                if notifier.level != .off {
                    MidnightCard {
                        VStack(spacing: 14) {
                            time("Good morning", $notifier.morning, NotificationPlan.morningRange)
                            Divider().overlay(Midnight.divider)
                            time("Evening summary", $notifier.evening, NotificationPlan.eveningRange)
                        }
                    }
                    Button(sent ? "Coming in a few seconds" : "Send me one now") {
                        sent = true
                        Task {
                            await notifier.sendSample()
                            try? await Task.sleep(for: .seconds(5))
                            sent = false
                        }
                    }
                    .buttonStyle(PillButtonStyle()).disabled(sent || notifier.isBlocked)
                    Text("On Saturdays the summary covers your week, from Sunday. It shows your steps, exercise and workouts if your phone has synced in the last 3 hours before it's due. If you don't open the app for a week, notifications stop until you do.")
                        .font(.footnote).foregroundStyle(Midnight.tertiary)
                }
            }
            .padding(20)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .background(Midnight.background.ignoresSafeArea())
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: phase) { await notifier.checkPermission() }
    }

    private func time(_ title: String, _ minutes: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
        let start = Calendar.current.startOfDay(for: Date())
        func at(_ m: Int) -> Date { Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: start) ?? start }
        return DatePicker(title, selection: Binding(get: { at(minutes.wrappedValue) }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            minutes.wrappedValue = min(max((c.hour ?? 0) * 60 + (c.minute ?? 0), range.lowerBound), range.upperBound)
        }), in: at(range.lowerBound)...at(range.upperBound), displayedComponents: .hourAndMinute)
        .font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.text)
    }
}
