import UIKit
import CloudKit
import PulseKit

/// Receives iCloud share links: competition invites and friend links.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    /// Cold launch from an invite link.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata { accept(metadata) }
    }

    /// App already running when the invite link is tapped.
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        accept(cloudKitShareMetadata)
    }

    private func accept(_ metadata: CKShare.Metadata) {
        Task { @MainActor in
            // A friend link only says who to add; there's nothing to join.
            if AppServices.shared.people.open(metadata) { return }
            await AppServices.shared.friends.accept(metadata)
            await AppServices.shared.syncFriendScores(force: true)
        }
    }
}
