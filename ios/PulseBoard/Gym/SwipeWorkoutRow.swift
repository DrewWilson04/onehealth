import SwiftUI
import UIKit
import PulseCore
import PulseKit

/// A recent workout. Swipe right for Edit and Delete, swipe left (or tap) for
/// the overview. Works inside a normal scrolling screen, unlike `.swipeActions`.
struct SwipeWorkoutRow: View {
    let workout: GymWorkout
    /// The one row whose menu is showing.
    @Binding var openRow: UUID?
    var onOpen: () -> Void
    var onEdit: () -> Void
    var onDelete: () -> Void

    @State private var drag: CGFloat = 0
    private static let menuWidth: CGFloat = 168
    private var isOpen: Bool { openRow == workout.id }

    private var offset: CGFloat {
        let x = (isOpen ? Self.menuWidth : 0) + drag
        if x > Self.menuWidth { return Self.menuWidth + (x - Self.menuWidth) * 0.2 }
        return x < -96 ? -96 + (x + 96) * 0.2 : x
    }

    var body: some View {
        GymWorkoutCard(workout: workout)
            .contentShape(Rectangle())
            .onTapGesture { if isOpen { settle(nil) } else { onOpen() } }
            .offset(x: offset)
            .background(alignment: .leading) { menu.opacity(offset > 1 ? 1 : 0) }
            .background(alignment: .trailing) { hint.opacity(offset < -1 ? 1 : 0) }
            .gesture(HorizontalPan(onChange: { x in
                if openRow != nil, !isOpen { openRow = nil }
                drag = x
            }, onEnd: end))
            .sensoryFeedback(.impact(weight: .light), trigger: isOpen)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onOpen() }
            .accessibilityAction(named: "Edit") { onEdit() }
            .accessibilityAction(named: "Delete") { onDelete() }
    }

    private var menu: some View {
        HStack(spacing: 8) {
            action("Edit", "pencil", Midnight.raised, Midnight.text) { settle(nil); onEdit() }
            action("Delete", "trash", Color(hex: 0xC93043), .white) { settle(nil); onDelete() }
        }
        .frame(width: Self.menuWidth - 8)
        .accessibilityHidden(true)
    }

    private func action(_ title: String, _ symbol: String, _ fill: Color, _ text: Color, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.headline)
                Text(title).font(.footnote.weight(.semibold))
            }
            .foregroundStyle(text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var hint: some View {
        VStack(spacing: 6) {
            Image(systemName: "figure.stand").font(.headline)
            Text("Overview").font(.footnote.weight(.semibold))
        }
        .foregroundStyle(Midnight.accent)
        .frame(width: 84)
        .accessibilityHidden(true)
    }

    private func end(_ x: CGFloat, _ velocity: CGFloat) {
        let landing = (isOpen ? Self.menuWidth : 0) + x + velocity * 0.12
        if !isOpen, landing < -72 {
            settle(nil)
            onOpen()
        } else {
            settle(landing > Self.menuWidth / 2 ? workout.id : nil)
        }
    }

    private func settle(_ row: UUID?) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            drag = 0
            if row != nil || isOpen { openRow = row }
        }
    }
}

/// A pan that only starts sideways, so the screen still scrolls up and down.
private struct HorizontalPan: UIGestureRecognizerRepresentable {
    var onChange: (CGFloat) -> Void
    var onEnd: (_ translation: CGFloat, _ velocity: CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let x = pan.translation(in: pan.view).x
        switch pan.state {
        case .began, .changed: onChange(x)
        case .ended: onEnd(x, pan.velocity(in: pan.view).x)
        case .cancelled, .failed: onEnd(0, 0)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer else { return true }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y) * 1.3
        }
    }
}

// MARK: Delete

private struct ConfirmDelete: ViewModifier {
    @Binding var workout: GymWorkout?
    var onDeleted: () -> Void
    @Environment(AppServices.self) private var services
    @State private var note: String?

    func body(content: Content) -> some View {
        content
            .alert("Delete this workout?", isPresented: Binding(get: { workout != nil }, set: { if !$0 { workout = nil } }), presenting: workout) { w in
                Button("Delete", role: .destructive) {
                    Task {
                        note = await GymStore.shared.remove(w, services: services)
                        if note == nil { onDeleted() }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text(message($0)) }
            .alert("Hidden here", isPresented: Binding(get: { note != nil }, set: { if !$0 { note = nil } })) {
                Button("OK") { onDeleted() }
            } message: { Text(note ?? "") }
    }

    private func message(_ w: GymWorkout) -> String {
        let app = PulseKitConfig.appName
        if w.isSample { return "\(w.name) is a sample workout." }
        if w.recordedElsewhere == true {
            return "\(w.name) was recorded by \(w.sourceName ?? "another app"), and only that app can delete it from Apple Health. \(app) will stop showing it, but it still counts toward your totals."
        }
        return w.healthKitID == nil ? "\(w.name) will be deleted. This can't be undone."
            : "\(w.name) will be deleted from \(app) and from Apple Health. This can't be undone."
    }
}

extension View {
    /// Asks before deleting; `onDeleted` runs once it's gone.
    func confirmDelete(_ workout: Binding<GymWorkout?>, onDeleted: @escaping () -> Void = {}) -> some View {
        modifier(ConfirmDelete(workout: workout, onDeleted: onDeleted))
    }
}
