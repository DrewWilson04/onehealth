import SwiftUI
import Observation

/// The app's highlight color, chosen in Account.
enum AccentChoice: String, CaseIterable, Identifiable {
    case yellow, red, blue
    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var color: Color {
        switch self {
        case .yellow: return Color(hex: 0xC8F560)
        case .red: return Color(hex: 0xFF5247)
        case .blue: return Color(hex: 0x5C9DFF)
        }
    }
}

/// Views that read `Midnight.accent` redraw when this changes.
@Observable
final class AccentStore: @unchecked Sendable {
    static let shared = AccentStore()
    private static let key = "profile.accent"

    var choice: AccentChoice { didSet { UserDefaults.standard.set(choice.rawValue, forKey: Self.key) } }

    private init() { choice = UserDefaults.standard.string(forKey: Self.key).flatMap(AccentChoice.init(rawValue:)) ?? .yellow }
}

struct AccentPicker: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("App color")
            MidnightCard {
                HStack(spacing: 10) {
                    ForEach(AccentChoice.allCases) { c in
                        let on = AccentStore.shared.choice == c
                        Button { AccentStore.shared.choice = c } label: {
                            VStack(spacing: 8) {
                                Circle().fill(c.color).frame(width: 40, height: 40)
                                    .overlay { if on { Image(systemName: "checkmark").font(.headline.weight(.heavy)).foregroundStyle(Midnight.background) } }
                                Text(c.title).font(.footnote.weight(.semibold)).foregroundStyle(on ? Midnight.text : Midnight.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 76)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
        }
    }
}
