# Challenges

**Status:** the client and its abstractions are built. Every challenge is a **local preview with generated sample participants**, gated by the `CHALLENGES_PREVIEW` build setting. There is no server yet.

**Reference implementation:**
- iOS: `ios/Packages/PulseCore/Sources/PulseCore/Challenges/`
- Web port: `web/src/core/activityScore.ts`

The Activity Score fixtures are in [`fixtures/activity_score_cases.json`](fixtures/activity_score_cases.json).

## Device-agnostic Activity Score (0–100 per day)

| Part | Points | Formula |
|---|---|---|
| Steps | 30 | `30 · min(steps, 15 000) / 15 000` |
| Active minutes | 30 | `30 · min(A, 90) / 90`, where `A = max(Apple exercise minutes, minutes in HR zones 2–5)` |
| Intensity | 25 | `25 · min(W, 120) / 120`, where `W = Σ zone minutes × weight` (Z1 0.5, Z2 1, Z3 1.5, Z4 2, Z5 2.5). Devices with **no HR data** use `W = workout minutes × 1.0`. |
| Sleep | 15 | 15 for 7–9 h asleep; 7 for 6–7 h or 9–10 h; otherwise 0 |

HR zones are percentages of heart-rate reserve, as defined in [scores.md](scores.md#strain--training-load-021--pro).

**Why it's fair across devices**
- **Max of two measures.** Apple Watch users have both exercise minutes and HR zones; Garmin, WHOOP, Oura and Fitbit users usually have only HR zones. Taking the max means nobody gets double credit and nobody is penalized for lacking Apple Exercise minutes.
- **Caps.** Every part is capped, so no single metric that a particular device inflates can dominate.
- **Dedup.** Steps come from deduplicated totals, so several devices worn together are never summed.
- **Phones without HR.** Users with only a phone still earn steps and workout points.

## Eligibility (always enforced on-device)
These are **never counted**:
- **Manual entries.** Samples with `HKWasUserEntered`, or written by this app, are excluded.
  - On iOS, cumulative totals are queried with `NOT (metadata.HKWasUserEntered == YES)`.
- **Estimated and gap-filled values.**
- **Implausible days.** These are flagged by the client-side `AntiCheat.check`: more than 80 000 steps, or more than 16 h of exercise. *Placeholder: the server will be authoritative.*

## Challenge model
- **Types:** `friends`, `local`, `global`, and `custom` (created by the user, Pro).
- **Metric:** Activity Score, steps, active minutes, workout minutes, or nights of 7–9 h sleep.
- **Rules:** aggregation (total / daily average / best day) plus an optional daily cap.
- **Ranking:** ties share a rank.

## Privacy
- **Shared data.** Only `DailyChallengeScore {challengeID, day, value}` would ever leave the device. Raw samples, sources and devices are never shared.
- **Opt-in.** Sharing is **opt-in per challenge** and off by default. Turning it off deletes previously queued scores.
- **Local challenges.** These use **city/region only**. Location is requested with reduced accuracy, reverse-geocoded to "City, Region", and the coordinates are discarded.
- **What syncs via CloudKit.** Membership and custom challenge configuration are synced as settings. Scores are not.

## Architecture
- **Protocols.**
  - `ChallengeService`: discover, joined, join/leave, sharing, create, submit.
  - `LeaderboardService`.
  - `DataProvider`: Apple Health now.
  - The UI depends only on these protocols.
- **Mock.** `MockChallengeService` is an actor with a deterministic seeded catalog and participants, all labeled "(sample)".
- **Server stubs (TODO):**
  - `ServerChallengeService` (server sync)
  - `AuthService` (Sign in with Apple)
  - `ChallengeNotificationService` (push)
  - `AntiCheat` (server validation plus App Attest)
  - Direct provider connectors for Fitbit, WHOOP, Garmin and Oura (OAuth via the server)
- **Before a real server ships:**
  - Declare `NSPrivacyCollectedDataTypeFitness` in `PrivacyInfo.xcprivacy`.
  - Update the App Privacy answers and the privacy policy.
  - Set `CHALLENGES_PREVIEW = NO` for the App Store if the server isn't ready (App Review 2.1 / 2.3).

## Friends (built)

Adding friends uses iCloud too (`FriendDirectory` in PulseKit; rules in `FriendBook`, `Username`, `FriendCode` and `InvitationSeal` in PulseCore, tested).

**Ways to add someone.** Each one only sends a request, which the other person accepts:
- **Link or QR code.** An iCloud share of a tiny record whose name holds the person's ID. The app reads the ID and never joins the share, so one link works for any number of people.
- **Username.** Exact matches only.
- **5-digit code.** Lasts 10 minutes. There are only 100,000, so they can't be permanent.
- **People from your competitions.** They already share the same iCloud ID.

**Public database records** (readable by anyone using the app, changeable only by their creator):

| Type | Record name | Fields |
|---|---|---|
| `FriendProfile` | `profile-<id>` | name, username, key (for sealing invitations) |
| `FriendUsername` | `username-<name>` | owner |
| `FriendCode` | `code-<digits>` | owner, expiresAt |
| `FriendLink` | `link-<from>-<to>` | from, to, name, username, toName, toUsername |
| `CompetitionInvite` | `invite-<challenge>-<from>-<to>` | from, to, challenge, sealed |

- Two people are friends when each has a link to the other. Removing someone deletes your link.
- A username is a record name, and iCloud lets only one person create it. That makes usernames unique without a server.
- iCloud stamps each record with its creator. Records whose creator doesn't match who they claim to be from are ignored.
- Invitations are sealed (HPKE) to the friend's key, because the competition link inside lets anyone join.

**Private database** (`friends` zone): declined and blocked people, dismissed invitations and the private key, encrypted, plus the record behind your friend link.

**Before TestFlight.** In the CloudKit Console, check that `FriendLink` and `CompetitionInvite` have *Queryable* indexes on `from` and `to`, remove any indexes on `FriendProfile`, `FriendUsername` and `FriendCode` so people can't be listed, then deploy the schema to Production.

**Limits.** No push notification for requests yet: they show as a badge on Challenges when the app opens. Codes from people who never open the app again stay taken. Offensive usernames aren't filtered.

**When a server is worth it.** iCloud covers friends and competitions of up to about 100 people. Public leaderboards, Android or web friends, cheat checks, moderation tools, or Apple rejecting health totals in iCloud (5.1.3) need one. `FriendsService` and `FriendDirectory` are the parts to swap.

## Friend competitions (built)

The **Friends** tab replaces the sample-participant preview. It's built on CloudKit sharing, so there's no server of our own:
- **Model:** `FriendsService` (PulseKit), with scoring in `FriendLeaderboard` (PulseCore, tested).
- **Storage:** each competition is a record zone in its creator's private iCloud database. The zone is shared zone-wide with `publicPermission = .readWrite`, so anyone with the invite link can join.
- **Joining:** iOS delivers the invite to `SceneDelegate`, which calls `CKContainer.accept`. The Info.plist sets `CKSharingSupported = true`.
- **Records:**
  - `Competition`: id, title, metric, start, end, win rule, target, daily cap, creator name.
  - `Score`: one per participant per day, holding participant ID, display name, day, value and updated time.
- **Uploads:** each phone uploads its own values for the last 7 days of the competition (late watch syncs still count). It runs on opening the tab, on pull-to-refresh, and after data changes, at most every 15 minutes.
  - Values come from `ChallengeDataSource`: HealthKit totals with `HKWasUserEntered` samples excluded, no estimated values, plus the plausibility check.

**Metrics:**
- steps
- exercise minutes, the higher of Apple Exercise minutes and HR-zone 2–5 minutes, so non-Apple wearables can compete
- workout time
- active calories
- walking + running distance
- flights climbed

**How someone wins** (chosen by the creator):

| Rule | Score | Winner |
|---|---|---|
| Most total | Sum of daily values | Highest at the end date |
| Best daily average | Mean of days with data | Highest at the end date |
| Best single day | Highest day | Highest at the end date |
| First to reach a target | Running total | First to reach the target, by day. The competition ends there. |
| Most days hitting a goal | Days with value ≥ the daily goal | Most days at the end date |

Ties share a rank, and finished competitions show the winner (or tied winners).

**Privacy:** only the display name and one number per day are shared, with the people in that competition. The owner can end a competition, which deletes the zone for everyone. A participant can leave, which removes the shared zone from their account.

**App Review:** these daily totals are derived from health data and stored in iCloud, so guideline 5.1.3(ii) is a rejection risk for the App Store. They're acceptable for TestFlight with friends. `FriendsService` is the only thing that would change if they move to a server.
