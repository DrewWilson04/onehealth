import SwiftUI

private struct IsActiveTabKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// False for tabs that are kept alive but not on screen.
    var isActiveTab: Bool {
        get { self[IsActiveTabKey.self] }
        set { self[IsActiveTabKey.self] = newValue }
    }
}

private struct LoadWhenActive: ViewModifier {
    let id: String
    let action: () async -> Void
    @Environment(\.isActiveTab) private var active
    @State private var loaded: String?

    func body(content: Content) -> some View {
        content.task(id: "\(active)|\(id)") {
            guard active, loaded != id else { return }
            await action()
            if !Task.isCancelled { loaded = id }
        }
    }
}

extension View {
    /// Like `.task(id:)`, but only while the tab is on screen, so data arriving
    /// in the background doesn't reload every tab.
    func loadWhenActive(_ id: String, _ action: @escaping () async -> Void) -> some View {
        modifier(LoadWhenActive(id: id, action: action))
    }
}
