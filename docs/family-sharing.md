# One family log through iCloud

One private invitation gives a caregiver access to every child in the family log. Either caregiver can add a child and both phones receive future entries. Reducer keeps no family roster. CloudKit tracks access. TestFlight distributes the app separately.

## Caregiver setup

1. On the original phone, open **Settings → Family log → Enable family log**. Confirm the upload of all existing children, including names, birthdays, weights, fever sessions, temperatures and doses. Leave this off to keep using Reducer locally.
2. Choose **Invite or manage caregivers** and send one invitation. Anyone invited can edit every child’s profile and change or delete entries.
3. On the other phone, install Reducer, open the invitation and accept. There is no need to create profiles first. Confirm that the latest entries appear on both phones. Profiles already local to the joining phone stay private and are marked **Only on this phone**. Children added after joining sync automatically.
4. Tap the iCloud status or choose **Sync now** in Settings to refresh. The timestamp records a check against iCloud. Another caregiver may still have offline edits. Confirm the last dose with them if uncertain. Review conflicting edits in the Family log section.
5. On a new phone using the same Apple Account, choose **Restore family log**. Restore checks both private and shared databases. It never matches names or overwrites a different local copy with the same ID.

One phone connects to one family log at a time. The owner can stop sharing while keeping private iCloud sync, or remove the entire family log from iCloud. A participant can leave. Downloaded copies stay on the phones. Changing Apple Accounts does not erase local files. Changes to Apple Family Sharing have no effect on access.

Existing individual shares from the earlier prototype stay separate. Sync them first. Disconnect them explicitly in Settings before enabling or joining a family log. Disconnecting an owned individual log deletes its iCloud zone and ends access for its participants. The phone keeps the local copy. Send a new family invitation after enabling the family log.

## Developer setup and two-device check

- Sign in to Xcode for the Reducer team. In Signing & Capabilities, verify Push Notifications and [iCloud with CloudKit](https://developer.apple.com/documentation/xcode/configuring-icloud-services/) on the main app. Register or select `iCloud.me.irace.reducer` for `me.irace.reducer` and refresh the automatic profile. The Live Activity extension needs no CloudKit access.
- Use a development build and a synthetic child to create the development schema. Confirm the `FeverLog` record type has `version` (Int64, currently 1) and `snapshot` (Asset). The app fetches by record ID and needs no custom query indexes. Verify share creation too.
- [Deploy the schema to production](https://developer.apple.com/documentation/cloudkit/deploying-an-icloud-container-s-schema) before testing through TestFlight. Development and production data are separate. Use the same environment on both devices. Review App Review and privacy disclosures below before distribution.
- Use different Apple Accounts. Check cold and warm invitation launches, resending a link, an existing unrelated local child, and a fresh install restoring the owner’s logs. Check that public link access is unavailable. Start with two children, then add another child offline on each phone. Refresh after reconnecting and confirm all four appear once on both phones with no additional invitations. Verify the unrelated local profile never appears on the owner’s phone.
- Log a temperature and dose in opposite directions. Check the dashboard, alerts and Live Activities. Test missed pushes by reopening the app. Edit offline on both devices, restart and refresh. Confirm independent additions survive once and competing edits require review. Try editing during a delete confirmation.
- Revoke access, verify subsequent updates no longer cross devices, and confirm the local copy remains. Check switching Apple Accounts never uploads a linked log under a different account.

## Implementation and limits

[CloudSync](../Reducer/CloudSync.swift) stores one record per child in a single custom zone named `ReducerFamily`. A [zone-wide CKShare](https://developer.apple.com/documentation/cloudkit/ckshare/init%28recordzoneid%3A%29) covers all records in that zone. The owner writes to the private database and other caregivers write to the shared database. Refresh enumerates zone changes from the beginning to discover new child IDs, then fetches each record independently. A versioned JSON asset holds one child. This keeps the schema small at the cost of transferring that child’s complete history on refresh. Display units, stagger, notifications and Live Activities stay local.

[FeverStore](../Reducer/FeverStore.swift) atomically saves the editable data and last common version together in the existing protected, backup-excluded JSON file. Old files default to local-only. [LogMerge](../Reducer/CloudLog.swift) compares IDs against that version, combines independent edits and respects deletions. CloudKit change tags protect against concurrent writes. Conflicting edits require a choice between two merged histories. Two independently created active sessions require ending one before retrying. Similar doses with different IDs remain separate.

Local changes trigger sync. Foregrounding, opening an entry form, tapping refresh and receiving a silent push also check for changes. Background delivery is best effort. Reopen or refresh after connectivity returns. Independent logging can produce duplicate doses. The app cannot guarantee that a timer reflects a dose still on another device.

## What comparable apps actually advertise

These are developer descriptions, not independent tests or evidence of a policy exception.

| App | Published behavior | Lesson for Reducer |
| --- | --- | --- |
| [MyKiddos](https://mykiddos.alplustech.com/articles/child-fever-log-privacy) | Saves child health entries locally, mirrors to private iCloud and explicitly names CKShare for inviting a caregiver. Its [sharing guide](https://mykiddos.alplustech.com/articles/mykiddos-caretaker-sharing) distinguishes ongoing access from a PDF. | Closest documented CloudKit precedent. Share a child and verify the second phone received the log. |
| [Oh Fever](https://ohfever.app/?lang=en) | An iCloud invitation shares a child’s temperatures, doses and notes with another caregiver, including Watch and widget views. | A single invitation can cover subsequent updates. |
| [Kidlylog](https://apps.apple.com/us/app/kidlylog/id6760323322) | Advertises caregiver dose sharing via iCloud without its own accounts or third-party servers. | This experience exists in the App Store. The listing does not specify its database implementation. |
| [Hoo-Ha](https://apps.apple.com/us/app/hoo-ha-period-cycle-tracker/id6771802722) | Version 1.6.0 describes partner sharing over local Wi-Fi/Bluetooth separately from optional iCloud sync. | Nearby partner sharing has a product precedent. The release notes do not establish background reliability or which APIs it uses. |

[StoreKit Family Sharing](https://developer.apple.com/documentation/storekit/supporting-family-sharing-in-your-app) concerns purchases. I found no public API for Reducer to identify other installations in the same iCloud family. [CKShare](https://developer.apple.com/documentation/cloudkit/ckshare/participant) instead lets an owner invite participants.

The examples make CloudKit worth asking Apple about. [Guideline 5.1.3(ii)](https://developer.apple.com/app-store/review/guidelines/#health-and-health-research) still prohibits storing personal health information in iCloud, with no explicit exception for manual entry or encryption. [Section 2.2](https://developer.apple.com/app-store/review/guidelines/#beta-testing) covers TestFlight. In a [direct question about private CloudKit](https://developer.apple.com/forums/thread/838493), App Review staff recommended a consultation. They did not give a public ruling.

A concrete question for App Review is “May an app that never reads HealthKit use private CloudKit and invite-only CKShare to sync a child’s manually entered name, birthday, weight, temperatures and medication doses between two consenting caregivers under 5.1.3(ii)?” The current implementation explores CloudKit. App Review acceptance remains unverified.

## Nearby fallback if needed

The following transports remain alternatives if CloudKit proves unsuitable. None is included in the current implementation.

| Option | What it gives us | Tradeoff |
| --- | --- | --- |
| [Wi-Fi Aware](https://developer.apple.com/documentation/WiFiAware/Connecting-paired-devices) with [DeviceDiscoveryUI](https://developer.apple.com/documentation/devicediscoveryui/) | Direct secure iPhone-to-iPhone connections without a router or internet. Apple handles pairing and remembers authorized peers. | Requires supported devices (Apple lists iPhone 12 and later) and runtime on both ends. Check availability on both phones. |
| [Bonjour and Network.framework](https://developer.apple.com/documentation/technotes/tn3151-choosing-the-right-networking-api) | Bonjour discovers the other app. Network.framework transfers data on the LAN or via Apple peer-to-peer Wi-Fi with `includePeerToPeer`. | Good fallback for unsupported hardware. Requires [local network permission and service declarations](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy), plus a trusted pairing flow and mutual authentication. Sharing Wi-Fi alone proves nothing about identity. |
| [Core Bluetooth](https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/CoreBluetoothBackgroundProcessingForIOSApps/PerformingTasksWhileYourAppIsInTheBackground.html) | One phone advertises a service and the other scans. A small batch of entries could travel directly over BLE. Certain Bluetooth events can wake suspended apps. | More protocol work for authentication, chunking, retries and restoration. Background discovery can slow down and execution windows are short. |

Use Network.framework for new work over the older [Multipeer Connectivity API](https://developer.apple.com/documentation/technotes/tn3213-moving-from-multipeer-connectivity-to-network-framework). Avoid broadcasting names, stable personal identifiers or health details.

### Can one phone stay in a pocket?

Wi-Fi Aware can connect while an app has background runtime. It does not by itself grant continuous execution or guarantee that an incoming connection wakes a [suspended app](https://developer.apple.com/forums/thread/717396). Two phones in the same kitchen may have different logs all evening.

Bluetooth is worth a separate test if opening both apps proves annoying. [Core Bluetooth on iOS 26 and later](https://developer.apple.com/documentation/corebluetooth) grants additional background privileges when a Bluetooth manager exists before an app starts a Live Activity in the foreground. Reducer already has optional fever timers in [SystemTimers](../Reducer/SystemTimers.swift). Test with and without a genuine active timer. Never require a timer to pair or assume that a Live Activity keeps arbitrary network code running. Test actual BLE transfer before considering a Bluetooth-triggered Wi-Fi handoff.

## Smallest experiment

Use synthetic entries on two physical iPhones with different Apple Accounts. Reducer targets iOS 27. Add the [Wi-Fi Aware capability and service declarations](https://developer.apple.com/documentation/WiFiAware/Adopting-Wi-Fi-Aware) in a prototype. Give the original phone the publisher role and the joining phone the subscriber role for [system pairing](https://developer.apple.com/videos/play/wwdc2025/228/). Either side can send changes over the resulting connection.

- **First gate** — Pair once, restart both apps and reconnect without another picker using the [paired device list](https://developer.apple.com/documentation/wifiaware/wapaireddevice). Restrict the connection to the chosen peer. Verify unpairing blocks future exchange. Test on home Wi-Fi and away from any access point with Wi-Fi enabled.
- **Usability gate** — Run ten foreground handoffs in each setting. Measure time from opening the second app to both phones acknowledging saved changes. Target under five seconds in at least nine of ten attempts per setting, and never report a false success. If discovery is unreliable, compare Bonjour before building a second transport.
- **Background experiment** — Repeat with one phone locked for 15 minutes, then both locked, Live Activities on and off, and after a force-quit. Record missed exchanges separately. Verify foreground recovery every time. If automatic pocket sync is important, repeat with BLE and measure battery cost.
