import Foundation

/// Cardio and sports: how people write them, the Apple Health type they're saved
/// as, and the muscles they mainly work (empty when it varies too much to say).
public enum CardioLibrary {
    public struct Kind: Sendable {
        public let name: String
        public let activityType: String
        public let muscles: [Muscle]
        let pattern: String

        fileprivate init(_ name: String, _ type: String, _ muscles: [Muscle], _ words: String) {
            self.name = name
            activityType = type
            self.muscles = muscles
            pattern = #"\b(?:"# + words + #")\b"#
        }
    }

    /// Order matters: "treadmill walk" is a walk.
    public static let all: [Kind] = [
        Kind("Walk", "walking", [], "walk|walks|walked|walking"),
        Kind("Hike", "hiking", [.quads, .glutes, .calves], "hike|hikes|hiked|hiking|ruck|rucked|rucking"),
        Kind("Jump rope", "jumpRope", [.calves, .quads], "jump(?:ed|ing)? ?rope|skipping rope|skip rope"),
        Kind("Run", "running", [.quads, .calves, .hamstrings, .glutes], "ran|run|runs|running|jog|jogs|jogged|jogging|treadmill|sprints?|sprinted"),
        Kind("Bike", "cycling", [.quads, .glutes], "bike|bikes|biked|biking|bicycle|cycled|cycling|spin|spinning|peloton"),
        Kind("Rowing", "rowing", [.lats, .quads, .glutes], "row|rower|rowed|rowing|erg"),
        Kind("Swim", "swimming", [.lats, .frontDelts], "swim|swims|swam|swimming"),
        Kind("Elliptical", "elliptical", [.quads, .glutes], "elliptical"),
        Kind("Stair climber", "stairClimbing", [.quads, .glutes, .calves], "stair ?masters?|stair ?climbers?|stair ?machine|step ?mill|stairs"),
        Kind("HIIT", "highIntensityIntervalTraining", [], "hiit|intervals?|interval training|circuits?|circuit training|tabata|boot ?camp"),
        Kind("CrossFit", "crossTraining", [], "crossfit|cross ?training|wod"),
        Kind("Yoga", "yoga", [], "yoga|vinyasa"),
        Kind("Pilates", "pilates", [.abs], "pilates"),
        Kind("Boxing", "boxing", [], "boxing|boxed|kick ?boxing|heavy bag|sparring|sparred"),
        Kind("Martial arts", "martialArts", [], "martial arts|bjj|jiu ?jitsu|karate|muay thai|mma|judo|wrestling"),
        Kind("Basketball", "basketball", [], "basketball|hoops"),
        Kind("Soccer", "soccer", [], "soccer"),
        Kind("Tennis", "tennis", [], "tennis"),
        Kind("Pickleball", "pickleball", [], "pickle ?ball"),
        Kind("Volleyball", "volleyball", [], "volleyball"),
        Kind("Golf", "golf", [], "golf|golfed|golfing"),
        Kind("Dance", "dance", [], "dance|danced|dancing|zumba"),
        Kind("Climbing", "climbing", [.lats, .forearms], "climbing|climbed|bouldering"),
        Kind("Skiing", "downhillSkiing", [.quads], "ski|skis|skied|skiing"),
        Kind("Snowboarding", "snowboarding", [.quads], "snowboard|snowboarded|snowboarding"),
        Kind("Stretching", "flexibility", [], "stretch|stretched|stretching|mobility"),
        Kind("Cardio", "mixedCardio", [], "cardio"),
    ]

    public static func find(_ text: String) -> Kind? { all.first { QuickLogParser.match($0.pattern, text) != nil } }
    public static func named(_ name: String) -> Kind? { all.first { $0.name == name } }
    public static func muscles(forActivity type: String) -> [Muscle] { all.first { $0.activityType == type }?.muscles ?? [] }
}
