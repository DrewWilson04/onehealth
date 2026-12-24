import SwiftUI
import PulseCore
import PulseKit

@main
struct PulseBoardApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                #if DEBUG
                .modifier(DemoScreen())
                #endif
                .environment(AppServices.shared)
                .environment(AppServices.shared.ingestionStatus)
                .environment(AppServices.shared.settings)
                .environment(AppServices.shared.entitlements)
                .environment(AppServices.shared.ai)
                #if DEBUG
                .task { await DemoMode.prepareIfRequested() }
                .task {
                    guard UserDefaults.standard.bool(forKey: "notifyCheck") else { return }
                    try? await Task.sleep(for: .seconds(8))
                    for line in await Notifier.shared.waiting() { print("CHECK \(line)") }
                    print("CHECK done")
                }
                .task {
                    guard UserDefaults.standard.bool(forKey: "friendsCheck") else { return }
                    for line in await AppServices.shared.people.check() { print("CHECK \(line)") }
                    print("CHECK done")
                }
                #endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { AppServices.shared.didBecomeActive() }
            if phase == .background { AppServices.shared.didEnterBackground() }
        }
    }
}
