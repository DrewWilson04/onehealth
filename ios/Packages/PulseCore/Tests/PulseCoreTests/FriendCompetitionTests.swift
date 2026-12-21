import XCTest
@testable import PulseCore

final class FriendCompetitionTests: XCTestCase {
    let start = DayKey(year: 2026, month: 12, day: 1)
    func comp(_ agg: ChallengeRules.Aggregation, target: Double? = nil, cap: Double? = nil, days: Int = 7, metric: ChallengeMetric = .steps) -> Challenge {
        Challenge(id: "c", title: "t", kind: .friends, metric: metric, start: start, end: start.addingDays(days - 1),
                  rules: ChallengeRules(aggregation: agg, dailyCap: cap, target: target))
    }
    func s(_ who: String, _ d: Int, _ v: Double, at t: TimeInterval = 0) -> FriendScore {
        FriendScore(participantID: who, displayName: who.capitalized, day: start.addingDays(d), value: v, updatedAt: Date(timeIntervalSince1970: t))
    }

    func testMostTotalAndTies() {
        let c = comp(.total)
        let st = FriendLeaderboard.standings(c, scores: [s("a", 0, 10_000), s("a", 1, 5_000), s("b", 0, 15_000), s("me", 0, 9_000)],
                                             myID: "me", today: start.addingDays(1))
        XCTAssertEqual(st.map(\.participantID), ["a", "b", "me"])
        XCTAssertEqual(st.map(\.rank), [1, 1, 3], "a and b tie on 15,000")
        XCTAssertTrue(st[2].isMe)
        XCTAssertTrue(FriendLeaderboard.winners(c, standings: st, today: start.addingDays(1)).isEmpty, "not finished yet")
        XCTAssertEqual(FriendLeaderboard.winners(c, standings: st, today: start.addingDays(7)).count, 2)
    }

    func testLatestUploadPerDayWinsAndNameUpdates() {
        let c = comp(.total)
        var late = s("a", 0, 12_000, at: 100); late.displayName = "Alex"
        let st = FriendLeaderboard.standings(c, scores: [s("a", 0, 3_000, at: 10), late], myID: nil, today: start)
        XCTAssertEqual(st.first?.score, 12_000)
        XCTAssertEqual(st.first?.displayName, "Alex")
    }

    func testAverageBestDayAndCap() {
        let scores = [s("a", 0, 30_000), s("a", 1, 2_000), s("b", 0, 9_000), s("b", 1, 9_000)]
        let avg = FriendLeaderboard.standings(comp(.dailyAverage), scores: scores, myID: nil, today: start.addingDays(2))
        XCTAssertEqual(avg.first?.participantID, "a")
        XCTAssertEqual(avg.first?.score, 16_000)
        let capped = FriendLeaderboard.standings(comp(.dailyAverage, cap: 20_000), scores: scores, myID: nil, today: start.addingDays(2))
        XCTAssertEqual(capped.first?.participantID, "a")
        XCTAssertEqual(capped.first?.score, 11_000)
        let best = FriendLeaderboard.standings(comp(.bestDay), scores: scores, myID: nil, today: start.addingDays(2))
        XCTAssertEqual(best.first?.score, 30_000)
    }

    func testRaceFirstToTargetWinsEvenWithLowerTotal() {
        let c = comp(.raceToTarget, target: 20_000)
        // a reaches 20k on day 1; b only on day 2 but ends with more.
        let scores = [s("a", 0, 12_000), s("a", 1, 9_000), s("b", 0, 5_000), s("b", 1, 5_000), s("b", 2, 40_000)]
        let st = FriendLeaderboard.standings(c, scores: scores, myID: nil, today: start.addingDays(2))
        XCTAssertEqual(st.map(\.participantID), ["a", "b"])
        XCTAssertEqual(st[0].reachedOn, start.addingDays(1))
        XCTAssertEqual(st[1].reachedOn, start.addingDays(2))
        XCTAssertEqual(st[0].progress, 1)
        XCTAssertTrue(FriendLeaderboard.isFinished(c, standings: st, today: start.addingDays(2)), "a race ends when someone reaches the target")
        XCTAssertEqual(FriendLeaderboard.winners(c, standings: st, today: start.addingDays(2)).map(\.participantID), ["a"])
        XCTAssertEqual(FriendLeaderboard.ruleDescription(c), "First to 20,000 steps wins")
    }

    func testDaysMeetingGoal() {
        let c = comp(.daysMeetingGoal, target: 10_000)
        let scores = [s("a", 0, 10_000), s("a", 1, 9_999), s("a", 2, 11_000), s("b", 0, 50_000)]
        let st = FriendLeaderboard.standings(c, scores: scores, myID: nil, today: start.addingDays(3))
        XCTAssertEqual(st.map(\.participantID), ["a", "b"])
        XCTAssertEqual(st[0].score, 2)
        XCTAssertEqual(FriendLeaderboard.ruleDescription(c), "Most days with 10,000+ steps wins")
    }

    func testScoresOutsideTheWindowIgnored() {
        let c = comp(.total, days: 2)
        let st = FriendLeaderboard.standings(c, scores: [s("a", -1, 99_000), s("a", 0, 1_000), s("a", 5, 99_000)], myID: nil, today: start.addingDays(9))
        XCTAssertEqual(st.first?.score, 1_000)
    }

    func testUploadDaysAndMetricValues() {
        let c = comp(.total, days: 30)
        XCTAssertEqual(FriendLeaderboard.uploadDays(c, today: start.addingDays(2)).count, 3)
        XCTAssertEqual(FriendLeaderboard.uploadDays(c, today: start.addingDays(20)).count, 8, "last 7 days + today")
        let i = ActivityInputs(steps: 8000, exerciseMinutes: 25, zoneMinutes: [2: 40], workoutMinutes: 50, activeEnergy: 512, distanceMeters: 6400, flightsClimbed: 12)
        XCTAssertEqual(ChallengeMetric.steps.dailyValue(i), 8000)
        XCTAssertEqual(ChallengeMetric.activeMinutes.dailyValue(i), 40, "max of Apple exercise minutes and HR-zone minutes")
        XCTAssertEqual(ChallengeMetric.workoutMinutes.dailyValue(i), 50)
        XCTAssertEqual(ChallengeMetric.activeEnergy.dailyValue(i), 512)
        XCTAssertEqual(ChallengeMetric.distance.dailyValue(i), 6400)
        XCTAssertEqual(ChallengeMetric.distance.toDisplay(6400), 6.4)
        XCTAssertEqual(ChallengeMetric.flightsClimbed.dailyValue(i), 12)
        XCTAssertFalse(ChallengeMetric.friendOptions.contains(.activityScore))
        XCTAssertFalse(ChallengeMetric.friendOptions.contains(.sleepTarget))
    }

    func testOldChallengesDecodeWithoutTarget() throws {
        let json = #"{"aggregation":"total","dailyCap":20000}"#.data(using: .utf8)!
        let r = try JSONDecoder().decode(ChallengeRules.self, from: json)
        XCTAssertNil(r.target)
    }
}
