import Foundation
import Observation
import PulseCore

/// On-device profile choices made during setup or in Account.
@MainActor
@Observable
final class Profile {
    static let shared = Profile()

    enum Body: String, CaseIterable, Identifiable {
        case male, female
        var id: String { rawValue }
        var title: String { self == .male ? "Male" : "Female" }
    }

    /// Bump when the terms change in a way people must agree to again.
    static let currentTermsVersion = 1

    @ObservationIgnored private let d = UserDefaults.standard

    /// Which figure the muscle map shows. Nil until chosen or read from Health.
    var body: Body? { didSet { d.set(body?.rawValue, forKey: "profile.body") } }
    /// Tab the app opens on.
    var startTab: AppTab { didSet { d.set(startTab.rawValue, forKey: "profile.startTab") } }
    /// Tiles in "At a glance", in order.
    var tiles: [GlanceTile] { didSet { d.set(tiles.map(\.rawValue), forKey: "profile.tiles") } }
    var acceptedTermsVersion: Int { didSet { d.set(acceptedTermsVersion, forKey: "profile.termsVersion") } }
    var setupComplete: Bool { didSet { d.set(setupComplete, forKey: "profile.setupComplete") } }
    /// Birthday typed in here, for when Apple Health has none or the wrong one.
    /// Set it through `AppServices.setBirthday`.
    var birthday: DayKey? { didSet { d.set(birthday?.description, forKey: "profile.birthday") } }
    /// People whose name the user chose to hide on leaderboards.
    var hiddenPeople: Set<String> { didSet { d.set(Array(hiddenPeople), forKey: "profile.hiddenPeople") } }

    private init() {
        body = d.string(forKey: "profile.body").flatMap(Body.init(rawValue:))
        startTab = d.string(forKey: "profile.startTab").flatMap(AppTab.init(rawValue:)) ?? .today
        tiles = (d.stringArray(forKey: "profile.tiles")?.compactMap(GlanceTile.init(rawValue:))) ?? GlanceTile.defaults
        acceptedTermsVersion = d.integer(forKey: "profile.termsVersion")
        setupComplete = d.bool(forKey: "profile.setupComplete")
        birthday = d.string(forKey: "profile.birthday").flatMap(DayKey.init(string:))
        hiddenPeople = Set(d.stringArray(forKey: "profile.hiddenPeople") ?? [])
    }

    var needsSetup: Bool { !setupComplete || acceptedTermsVersion < Self.currentTermsVersion }

    func reset() {
        body = nil
        startTab = .today
        tiles = GlanceTile.defaults
        birthday = nil
        acceptedTermsVersion = 0
        hiddenPeople = []
        AccentStore.shared.choice = .yellow
        setupComplete = false
    }
}
