import XCTest
@testable import PulseCore

final class FriendBookTests: XCTestCase {
    let me = FriendPerson(id: "me", name: "Me")
    let sam = FriendPerson(id: "sam", name: "Sam", username: "sam_runs")
    let kai = FriendPerson(id: "kai", name: "Kai")

    func testBothSidesHaveToAgree() {
        let toSam = FriendLink(from: me, to: sam), fromSam = FriendLink(from: sam, to: me)
        XCTAssertEqual(FriendBook(mine: [toSam], theirs: []).sent, [sam])
        XCTAssertEqual(FriendBook(mine: [toSam], theirs: []).friends, [])
        XCTAssertEqual(FriendBook(mine: [], theirs: [fromSam]).requests, [sam])
        XCTAssertEqual(FriendBook(mine: [], theirs: [fromSam]).friends, [])
        let both = FriendBook(mine: [toSam], theirs: [fromSam])
        XCTAssertEqual(both.friends, [sam])
        XCTAssertTrue(both.requests.isEmpty && both.sent.isEmpty)
    }

    func testUsesTheNameAFriendHasNow() {
        let old = FriendPerson(id: "sam", name: "Samuel")
        XCTAssertEqual(FriendBook(mine: [FriendLink(from: me, to: old)], theirs: [FriendLink(from: sam, to: me)]).friends.map(\.name), ["Sam"])
    }

    func testDeclinedStaysAwayUntilIAddThem() {
        let theirs = [FriendLink(from: sam, to: me)]
        XCTAssertEqual(FriendBook(mine: [], theirs: theirs, hidden: ["sam"]), FriendBook())
        XCTAssertEqual(FriendBook(mine: [FriendLink(from: me, to: sam)], theirs: theirs, hidden: ["sam"]).friends, [sam])
    }

    func testBlockedNeverAppears() {
        let b = FriendBook(mine: [FriendLink(from: me, to: sam)], theirs: [FriendLink(from: sam, to: me), FriendLink(from: kai, to: me)], blocked: ["sam"])
        XCTAssertEqual(b.requests, [kai])
        XCTAssertTrue(b.friends.isEmpty && b.sent.isEmpty)
    }

    func testUsernames() {
        XCTAssertEqual(Username.clean("  @Sam_Runs "), "sam_runs")
        XCTAssertNil(Username.problem("sam_runs"))
        for bad in ["ab", "sam runs", "sam-runs", "séb", "support", "12345", String(repeating: "a", count: 21)] {
            XCTAssertNotNil(Username.problem(bad), bad)
        }
    }

    func testCodes() {
        for _ in 0..<500 { let c = FriendCode.random(); XCTAssertEqual(FriendCode.parse(c), c) }
        XCTAssertEqual(FriendCode.parse(" 04 213 "), "04213")
        for bad in ["1234", "123456", "12a45", "sam_runs", "٤٢١٣٥"] { XCTAssertNil(FriendCode.parse(bad), bad) }
    }

    // Linux, where CI runs these tests, has no CryptoKit.
    #if canImport(CryptoKit)
    func testOnlyTheFriendCanOpenAnInvitation() throws {
        let i = CompetitionInvitation(challengeID: "c1", title: "Step off", rule: "Most steps", end: DayKey(string: "2027-01-10")!,
                                      url: URL(string: "https://www.icloud.com/share/abc")!)
        let mine = InvitationSeal.newPrivateKey()
        let sealed = try InvitationSeal.seal(i, to: InvitationSeal.publicKey(for: mine))
        XCTAssertEqual(try InvitationSeal.open(sealed, with: mine), i)
        XCTAssertThrowsError(try InvitationSeal.open(sealed, with: InvitationSeal.newPrivateKey()))
        XCTAssertNil(String(decoding: sealed, as: UTF8.self).range(of: "icloud"))
    }
    #endif

    func testOnlyICloudLinksAreSafe() {
        func safe(_ u: String) -> Bool {
            CompetitionInvitation(challengeID: "c", title: "", rule: "", end: DayKey(string: "2027-01-10")!, url: URL(string: u)!).isSafe
        }
        XCTAssertTrue(safe("https://www.icloud.com/share/abc"))
        for bad in ["http://www.icloud.com/share/abc", "https://icloud.com.evil.example/share", "https://noticloud.com/x", "tel:123"] { XCTAssertFalse(safe(bad), bad) }
    }
}
