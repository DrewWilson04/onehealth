import SwiftUI
import PulseCore

/// "12 day streak" with a flame. Used next to names.
struct StreakLabel: View {
    let days: Int
    var body: some View {
        Label("\(days) day streak", systemImage: "flame.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(Midnight.energy)
            .labelStyle(.titleAndIcon)
    }
}

/// Streak as a small circle for a screen's header: a flame with the number of
/// days inside it. Tapping it shows the full card.
struct StreakCircle: View {
    let streak: StreakInfo?
    @State private var showing = false

    private var days: Int { streak?.current ?? 0 }

    var body: some View {
        Button { showing = true } label: {
            Image(systemName: "flame.fill").font(.system(size: 31)).foregroundStyle(days > 0 ? Midnight.energy : Midnight.track)
                .overlay {
                    // Sits in the widest part of the flame, dark on orange.
                    Text("\(days)").font(.system(size: days > 99 ? 9 : 12, weight: .black, design: .rounded))
                        .foregroundStyle(days > 0 ? Midnight.background : Midnight.secondary)
                        .offset(y: 6)
                }
                .frame(width: 44, height: 44)
                .background(Midnight.card, in: Circle())
                .overlay(Circle().strokeBorder(streak?.metCurrentPeriod == true ? Midnight.energy : Midnight.cardBorder, lineWidth: streak?.metCurrentPeriod == true ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Streak: \(days) \(days == 1 ? "day" : "days")")
        .accessibilityHint("Shows the last seven days")
        .popover(isPresented: $showing) {
            StreakCard(streak: streak).frame(width: 330).padding(12)
                .background(Midnight.sheet)
                .presentationCompactAdaptation(.popover)
        }
    }
}

/// Days of consistency with the last seven days underneath.
struct StreakCard: View {
    let streak: StreakInfo?

    private var days: Int { streak?.current ?? 0 }

    var body: some View {
        MidnightCard {
            HStack(spacing: 14) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(days > 0 ? Midnight.energy : Midnight.tertiary)
                    .frame(width: 48, height: 48)
                    .background((days > 0 ? Midnight.energy : Midnight.tertiary).opacity(0.14), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(Midnight.display(20)).foregroundStyle(Midnight.text)
                    Text(detail).font(.footnote).foregroundStyle(Midnight.secondary)
                    if let recent = streak?.recent {
                        HStack(spacing: 5) {
                            ForEach(Array(recent.enumerated()), id: \.offset) { _, met in
                                Capsule().fill(met ? Midnight.energy : Midnight.track).frame(height: 5)
                            }
                        }
                        .frame(maxWidth: 170)
                        .padding(.top, 5)
                        .accessibilityHidden(true)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        days == 0 ? "Start your streak" : "\(days) \(days == 1 ? "day" : "days") of consistency"
    }

    private var detail: String {
        guard let s = streak else { return "Hit your step goal, exercise goal or log a workout." }
        if s.metCurrentPeriod { return s.current >= s.longest && s.longest > 1 ? "Today counts. This is your best ever." : "Today counts. Best ever: \(s.longest)." }
        return days == 0 ? "Hit your step goal, exercise goal or log a workout today."
            : "Hit a goal or log a workout today to keep it going."
    }
}
