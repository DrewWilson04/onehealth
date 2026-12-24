import UIKit
import BackgroundTasks
import UserNotifications
import PulseKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        PulseKitConfig.bootstrap()
        WatchBridge.shared.activate()
        UNUserNotificationCenter.current().delegate = Notifier.shared
        registerBackgroundTasks()
        // HealthKit background delivery requires observer queries to be set up
        // at launch, including background launches triggered by HealthKit.
        AppServices.shared.startObserversIfAuthorized()
        return true
    }

    /// Routes scenes through SceneDelegate so iCloud invite links reach the app.
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }

    private func registerBackgroundTasks() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: PulseKitConfig.backfillTaskIdentifier, using: nil) { task in
            guard let task = task as? BGProcessingTask else { return }
            let work = Task {
                await AppServices.shared.ingestion.runBackfill()
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = {
                work.cancel()
                // Progress is checkpointed per chunk; the next run resumes.
            }
            AppServices.scheduleBackgroundWork()
        }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: PulseKitConfig.refreshTaskIdentifier, using: nil) { task in
            let work = Task {
                await AppServices.shared.ingestion.refreshAll()
                await AppServices.shared.afterDataChange()
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = { work.cancel() }
            AppServices.scheduleBackgroundWork()
        }
    }
}
