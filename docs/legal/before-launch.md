# Legal and safety checklist

The app shows `terms-of-service.md` and `privacy-policy.md` from this folder, and the website publishes the same files. These are careful drafts, not legal advice. **Have a lawyer review both before the app is public.** Testing with yourself and a few friends is lower risk, but the documents still need a real contact first.

## Update before anyone besides the owner and family uses it

These are temporary, chosen on December 23, 2026 for testing with family.

- [ ] `LEGAL_NAME` is "One Health". Change it to your legal name or a registered company. An agreement with a name that isn't registered may not protect you. An LLC keeps app liability separate from you personally; ask the lawyer whether it's worth it.
- [ ] `SUPPORT_EMAIL` is the owner's personal address, kept in `ios/Config/Local.xcconfig` on their Mac so it isn't in this public repository. Change it to an address made for this app, and put that one in `AppConfig.xcconfig`. It also turns on "Report name".
- [ ] `GOVERNING_LAW` is "the State of Ohio". Confirm it with the lawyer.
- [ ] Set the same three values in `web/src/brand.ts` before publishing the website. Its email is blank for now.
- [ ] Set `LEGAL_DETAILS_FINAL = YES` in `ios/Config/AppConfig.xcconfig`. Until then, every Release build shows a reminder.

## Apple rules to settle before the App Store

- [ ] **Guideline 5.1.3(ii): no personal health information in iCloud.** Competitions and shared streaks put daily totals made from Apple Health data into iCloud. This was accepted for testing with friends. Apple may reject it for the App Store. The fixes are a small server for competitions, or launching without friend competitions.
- [ ] **Guideline 1.2: content from other users.** Names are visible to others. The app limits their length, lets people hide, block or report someone, and lets them leave. Apple may also ask for a filter for offensive names and a way for the organizer to remove someone. Neither exists yet.
- [ ] **Guideline 5.1.1: privacy policy link.** Publish the website, then set `PRIVACY_POLICY_URL` and enter it in App Store Connect, along with the terms as a custom license agreement.
- [ ] **App Privacy answers.** Recheck "Data Not Collected" with the lawyer because of competitions, the friends directory (names, usernames and who added whom are in the app's public iCloud database, which you can open in the CloudKit Console) and food lookups (food names and barcodes go to USDA and Open Food Facts). If a server is added, it's no longer true.
- [ ] **Food databases.** Use your own USDA key, kept out of this public repository, and ask USDA for a higher limit if needed: the default is 1,000 requests an hour. Fill in the Open Food Facts API usage form and confirm its license terms (ODbL). Its limit is about 10 searches a minute.
- [ ] **iCloud indexes for friends.** Before TestFlight, follow "Before TestFlight" under Friends in `docs/challenges.md`. Without it, friends work in builds from Xcode but not in TestFlight or App Store builds.
- [ ] **Age rating.** Answer the questionnaire honestly about health content and competitions.
- [ ] **Names and marks.** Search for other apps called PulseBoard before launch. Don't use "Body Battery" (Garmin), "Strain Coach" (WHOOP) or similar names from other companies.

## Already in the app

- Setup asks people to confirm their age, accept the terms and acknowledge that the app isn't medical advice. A new terms version asks again (`Profile.currentTermsVersion`).
- Health permission is explained before Apple's screen appears, and saying no still lets people in.
- Streak sharing is off until someone turns it on.
- Low readiness suggests rest, and rest days with a walk can still count for the streak.
- Account, then Privacy controls, shows what's shared and has Delete my data.
- Health data on the device is encrypted while locked after a restart and kept out of iCloud backups.
- No analytics, ads or tracking.

## Ask the lawyer

- Do Washington's My Health My Data Act and similar state laws apply, and is a separate consumer health data policy page needed?
- Does the FTC Health Breach Notification Rule apply, and what would you do if shared scores leaked?
- Is the age rule right for where you'll offer the app?
- Should disputes go to arbitration? The terms don't include that now.
- Do you need liability insurance before a public launch?
