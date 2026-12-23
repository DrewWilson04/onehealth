import SwiftUI
import PulseCore

/// "How hard was it?" (1 to 11) and notes. The rating also moves the recovery
/// estimate, see `RecoveryModel`.
struct WorkoutFeelFields: View {
    @Binding var rating: Int?
    @Binding var notes: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            EffortScale(rating: $rating)
            TextField("Notes", text: $notes, axis: .vertical)
                .lineLimit(2...6)
                .padding(12)
                .background(Midnight.track, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

struct EffortScale: View {
    @Binding var rating: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("How hard was it?").font(.headline).foregroundStyle(Midnight.text)
                Spacer()
                Text(rating.map { "\($0) · \(RecoveryModel.effortLabel($0))" } ?? "Not rated")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(rating == nil ? Midnight.tertiary : Midnight.accent)
            }
            HStack(spacing: 4) {
                ForEach(1...GymWorkout.maxRating, id: \.self) { n in
                    let on = n <= (rating ?? 0)
                    Button { rating = rating == n ? nil : n } label: {
                        Text("\(n)")
                            .font(.footnote.weight(.bold).monospacedDigit())
                            .foregroundStyle(on ? Midnight.background : Midnight.secondary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(on ? Midnight.accent : Midnight.track, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("How hard was it, 1 to \(GymWorkout.maxRating)")
            .accessibilityValue(rating.map { "\($0), \(RecoveryModel.effortLabel($0))" } ?? "Not rated")
            .accessibilityAdjustableAction { d in
                switch d {
                case .increment: rating = min(GymWorkout.maxRating, (rating ?? 0) + 1)
                case .decrement: rating = max(1, (rating ?? 2) - 1)
                @unknown default: break
                }
            }
        }
        .sensoryFeedback(.selection, trigger: rating)
    }
}
