import SwiftUI
import PulseCore

/// What the colors mean, how recovery is estimated and the studies behind it.
struct RecoveryInfoView: View {
    @Environment(\.dismiss) private var dismiss

    private let meaning: [(RecoveryStatus, String)] = [
        (.overworked, "You lifted with it again while it was still red. Cardio doesn't count."),
        (.justTrained, "First third of recovery. Give it a break."),
        (.recovering, "Second third. Light work is fine."),
        (.soon, "Last third. Almost there."),
        (.ready, "Recovered, or not trained yet."),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(meaning, id: \.0) { s, text in
                            HStack(alignment: .top, spacing: 12) {
                                StatusDot(color: s.color, size: 14).padding(.top, 3)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.label).font(.headline).foregroundStyle(Midnight.text)
                                    Text(text).font(.subheadline).foregroundStyle(Midnight.secondary)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    section("What sets the time", [
                        "A light session takes about a day and a half. Every set adds about 4 hours for the main muscle and 2 for helpers.",
                        "Rating a workout 8 or more adds 12 to 24 hours. Rating it 4 or less takes 12 off.",
                        "Cardio counts for 1 to 2 days, depending on how long it was.",
                        "It's always between 1 and 4 days.",
                    ])
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader("The research")
                        ForEach(RecoveryModel.sources) { s in
                            Link(destination: s.url) {
                                MidnightCard(radius: 18, padding: 14) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(s.title).font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.accent).multilineTextAlignment(.leading)
                                        Text(s.finding).font(.footnote).foregroundStyle(Midnight.secondary).multilineTextAlignment(.leading)
                                    }
                                }
                            }
                        }
                    }
                    Text("The studies show that more sets and more effort take longer to recover from. The exact hours are our own estimate, and people differ a lot. If a muscle still hurts, wait. This isn't medical advice.")
                        .font(.footnote).foregroundStyle(Midnight.tertiary)
                }
                .padding(20)
            }
            .background(Midnight.sheet.ignoresSafeArea())
            .navigationTitle("Recovery colors")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func section(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title)
            ForEach(lines, id: \.self) { Text($0).font(.subheadline).foregroundStyle(Midnight.secondary) }
        }
    }
}
