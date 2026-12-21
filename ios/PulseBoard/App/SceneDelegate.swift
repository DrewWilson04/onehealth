import UIKit
import CloudKit
import PulseKit

/// Receives iCloud share invitations (friend competition invite links).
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
            await AppServices.shared.friends.accept(metadata)
            await AppServices.shared.syncFriendScores(force: true)
        }
    }
}
