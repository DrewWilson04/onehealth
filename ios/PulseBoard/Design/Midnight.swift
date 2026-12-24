import SwiftUI

/// "Midnight" design language: near-black ground, raised cards, one lime
/// accent and a color per metric. The whole app is dark (see RootView).
enum Midnight {
    static let background = Color(hex: 0x0A0B0E)
    static let card = Color(hex: 0x14161B)
    static let cardBorder = Color(hex: 0x1F2228)
    static let raised = Color(hex: 0x1E2127)
    static let sheet = Color(hex: 0x17191F)
    static let track = Color(hex: 0x23262D)
    static let divider = Color(hex: 0x23262D)
    static let tabBar = Color(hex: 0x0E1014)

    static let text = Color(hex: 0xF4F5F7)
    static let secondary = Color(hex: 0xA0A6B1)
    static let tertiary = Color(hex: 0x8A909C)

    /// Yellow, red or blue: the user picks in Account.
    static var accent: Color { AccentStore.shared.choice.color }
    static let sleep = Color(hex: 0x9B8CFF)
    static let strain = Color(hex: 0x4CC2FF)
    static let energy = Color(hex: 0xFFB547)
    static let heart = Color(hex: 0xFF5A6E)
    static let steps = Color(hex: 0x2EE6C5)
    static let calories = Color(hex: 0xFF7A45)

    static let improving = Color(hex: 0x5BE49B)
    static let declining = Color(hex: 0xFF8A4C)

    static let awake = Color(hex: 0xFF9F6E)
    static let rem = Color(hex: 0x7FD4FF)
    static let core = Color(hex: 0x5B8CFF)
    static let deep = Color(hex: 0x7357FF)

    /// Big, tight display numbers and titles.
    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy) }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

// MARK: Building blocks

struct MidnightCard<Content: View>: View {
    var radius: CGFloat = 22
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Midnight.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Midnight.cardBorder, lineWidth: 1))
    }
}

/// Screen title in the Midnight style (replaces the system large title).
struct ScreenTitle<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center) {
            Text(title)
                .font(Midnight.display(34))
                .tracking(-0.6)
                .foregroundStyle(Midnight.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            trailing
        }
    }
}

extension ScreenTitle where Trailing == EmptyView {
    init(_ title: String) { self.init(title: title) { EmptyView() } }
}

struct SectionHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Midnight.display(20)).foregroundStyle(Midnight.text)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle).font(.footnote).foregroundStyle(Midnight.secondary)
                }
            }
            Spacer()
            trailing
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil) { self.init(title: title, subtitle: subtitle) { EmptyView() } }
}

/// Circular progress ring with a rounded cap.
struct ScoreRing: View {
    let progress: Double
    let color: Color
    var lineWidth: CGFloat = 12

    var body: some View {
        ZStack {
            Circle().stroke(Midnight.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0, min(1, progress)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .accessibilityHidden(true)
    }
}

/// Thin horizontal progress bar.
struct ProgressBar: View {
    let progress: Double
    let color: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Midnight.track)
                Capsule().fill(color).frame(width: geo.size.width * max(0, min(1, progress)))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Bar under a screen title that switches between its pages.
struct PageBar<Page: Hashable & Identifiable>: View {
    let pages: [Page]
    @Binding var selection: Page
    let title: (Page) -> String
    @Namespace private var highlight

    var body: some View {
        HStack(spacing: 4) {
            ForEach(pages) { p in
                let selected = p == selection
                Button { withAnimation(.snappy(duration: 0.25)) { selection = p } } label: {
                    Text(title(p)).font(.subheadline.weight(.bold))
                        .foregroundStyle(selected ? Midnight.background : Midnight.secondary)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background { if selected { Capsule().fill(Midnight.accent).matchedGeometryEffect(id: "selected", in: highlight) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Midnight.card, in: Capsule())
        .overlay(Capsule().strokeBorder(Midnight.cardBorder, lineWidth: 1))
    }
}

struct StatusDot: View {
    let color: Color
    var size: CGFloat = 10
    var body: some View { Circle().fill(color).frame(width: size, height: size).accessibilityHidden(true) }
}

/// Primary lime capsule button.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration) }

    /// A view of its own, so it redraws when the app color changes.
    private struct Label: View {
        let configuration: Configuration
        var body: some View {
            configuration.label
                .font(.headline.weight(.heavy))
                .foregroundStyle(Midnight.background)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Midnight.accent.opacity(configuration.isPressed ? 0.8 : 1), in: Capsule())
        }
    }
}

/// Dark pill button (secondary actions in headers).
struct PillButtonStyle: ButtonStyle {
    var filled = false
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration, filled: filled) }

    private struct Label: View {
        let configuration: Configuration
        let filled: Bool
        var body: some View {
            configuration.label
                .font(.subheadline.weight(.bold))
                .foregroundStyle(filled ? Midnight.background : Midnight.text)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(filled ? Midnight.accent : Midnight.card, in: Capsule())
                .overlay(Capsule().strokeBorder(filled ? Color.clear : Midnight.cardBorder, lineWidth: 1))
                .opacity(configuration.isPressed ? 0.8 : 1)
        }
    }
}

extension View {
    /// Solid ground for a button pinned to the bottom, so the content that
    /// scrolls behind it doesn't show through.
    func pinnedBar(_ ground: Color) -> some View {
        self
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(ground.ignoresSafeArea(edges: .bottom))
    }

    /// Standard scrolling screen chrome: dark ground, 20 pt gutters.
    func midnightScreen() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(Midnight.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
    }
}
