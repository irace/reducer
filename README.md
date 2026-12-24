<p align="center">
  <img src="Reducer/Assets.xcassets/AppIcon.appiconset/ReducerThermometerIcon.png" width="112" alt="Reducer app icon">
</p>

<h1 align="center">Reducer</h1>

<p align="center">A fever and medicine log for families on iPhone.</p>

When you take over from another caregiver, three questions come up fast. How high did the fever get? What did we give? When was the last dose? Reducer puts temperatures and medicine on one timeline for each child, with a separate countdown for each medicine.

| Fever dashboard | Logging medicine | Session summary |
| :---: | :---: | :---: |
| [![Maya’s latest ear reading, temperature trend and two medicine countdowns](docs/screenshots/dashboard.png)](docs/screenshots/dashboard.png) | [![Motrin selected with a timing warning and a bottle confirmation switch](docs/screenshots/medicine.png)](docs/screenshots/medicine.png) | [![Fever duration, peak temperature and a timeline of readings and doses](docs/screenshots/history.png)](docs/screenshots/history.png) |

*Screenshots use fictional profiles and entries. Select an image to see it full size.*

## Tracking a fever

1. **Add a child in Settings.** Save their weight in pounds or kilograms and optionally add a birthday. Switch between children at the top of the dashboard, even when more than one has a fever.
2. **Tap “Start a fever.”** Log a temperature in °F or °C, how you took it and when. The dashboard shows the latest reading and a trend line. Ear readings can also show an age-based range.
3. **Record medicine given.** Choose Tylenol (acetaminophen) or Motrin (ibuprofen). Add the amount in mL or mg if known. For supported ages and weights, you can check the U.S. label amount after confirming the bottle matches the displayed product and strength.
4. **Review the timeline.** Add a missed entry with its original time, correct a reading or delete a duplicate. Reducer recalculates the timers when the dose history changes.
5. **Tap “End” to save the session.** Alerts stop and the fever ends at the latest dose or temperature reading. An empty log ends at its start time. To continue the same log, open it in fever history and tap “Resume fever” when that child has no active fever. Recent doses still count toward timers in a new session.

### Reading the timers

Each countdown shows which rule sets its end time. Reducer checks the interval since the last dose of that medicine, its rolling 24-hour dose count and an optional three-hour stagger between medicines. The stagger is on by default and applies to every child. You can change it in Settings.

Reducer warns about entries inside a waiting interval and lets you record a dose that was already given. Optional notifications and Lock Screen Live Activities let you follow timers outside the app. Live Activities show the child’s name.

**A finished timer only means time has elapsed.** It doesn't tell you whether another dose is needed. Follow the bottle’s directions or your clinician’s instructions. Use the stagger only if your child’s clinician has advised alternating medicines.

## Keeping a family log

Reducer works offline. By default, it stores the log on the phone in a protected file excluded from backups.

To share, open **Settings → Family log → Enable family log**. This uploads all existing profiles and histories to iCloud. Invited caregivers can edit or delete entries for every child in the family log, including children added later. Profiles already on a joining phone stay private.

An offline dose may be missing from another phone’s countdown. Use **Sync now** and confirm the last dose with the other caregiver if you're unsure. The [family log guide](docs/family-sharing.md) covers invitations, restore, conflicts and what happens when someone leaves.

## Run it locally

Open [Reducer.xcodeproj](Reducer.xcodeproj) in Xcode 27, select the **Reducer** scheme and run on an iPhone simulator with iOS 27. Press **⌘U** to run the tests. You can try the local log without setting up iCloud.

For your own device build, select your signing team and use your own bundle identifiers for the app and Live Activity extension. For sync, also update the container ID in [Reducer.entitlements](Reducer/Reducer.entitlements) and [CloudSync.swift](Reducer/CloudSync.swift). See the [CloudKit setup and two-device checks](docs/family-sharing.md#developer-setup-and-two-device-check) before distributing a build. App Review acceptance of health data sync through iCloud remains unverified.

## Build your own Reducer with an agent

Copy this prompt into a coding agent. It defaults to Android. Change the first line for another platform, or ask the agent to start from the existing Xcode project for an iPhone version.

```text
Build me a personal version of Reducer for Android using Kotlin and Jetpack
Compose. Implement it in this workspace, run it and test it.

Read https://github.com/irace/reducer first. Clone it into a separate
reference directory if needed. Use the README screenshots for the user
flows and the Swift source and tests for behavior. Adapt the interface to
the target platform. Use my own app ID and keep all sample data fictional.

Start with a working offline app. No account or backend should be needed.

1. Read Reducer/FeverData.swift and FeverStore.swift. Model children,
   fever sessions and timestamped entries with stable IDs. Store data
   privately on device, exclude it from backups and preserve unreadable
   files. Allow one active fever per child and several children at once.

2. Use DashboardView.swift, DashboardCards.swift, Forms.swift and
   FeverHistoryView.swift as the screen guide. Make the selected child
   obvious. Keep the latest reading, trend, two countdowns and logging
   actions easy to reach. Support °F/°C, measurement method, lb/kg,
   optional birthday, and optional dose amounts in mL or mg. Allow
   backdating, editing and deleting. Show past sessions by year with
   duration, peak and a combined timeline.

3. Port MedicationRules into pure functions with an injectable clock.
   Use each child's entire dose history across sessions. Ignore future
   doses. For each medicine use the latest end time from its own interval,
   the rolling 24-hour count and the optional stagger. Show the reason.
   Warn before recording an early dose, but allow accurate logging of
   what already happened. Never present elapsed time as advice to dose.

4. Treat product labels and age-based temperature ranges separately from
   logging. Verify them against current primary sources for my region.
   Leave unverified lookups off. Never infer a concentration or extrapolate
   beyond a label. Require a matching bottle before showing a label amount.

5. Adapt SystemTimers.swift and ReducerLiveActivity/ to native reminders
   and an optional ongoing notification. Recalculate after edits, restart
   and permission changes. End reminders when a session ends. Keep the
   dashboard usable if notifications are denied.

Port the cases in ReducerTests/MedicationRulesTests.swift. Prove that a
new session retains a recent dose, removing a duplicate updates the timer,
a backdated reading can extend the session and one child's edits never
affect another. Test persistence across relaunch. Capture emulator
screenshots with mock data and give me build and test instructions.
Tell me what you actually ran and what remains unverified.

Keep caregiver sharing out of the first build. If I request it later,
read docs/family-sharing.md, Reducer/CloudLog.swift and
ReducerTests/CloudLogTests.swift first. Propose a platform-appropriate
design covering consent, private local profiles, offline edits, conflict
review, stale timers and revocation before uploading any data.
```

## License

Reducer is licensed under the [MIT License](LICENSE). Copyright © 2026 Bryan Irace.
