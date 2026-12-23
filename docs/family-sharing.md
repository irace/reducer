# Nearby sharing for Reducer

**Recommendation** — Prototype Apple’s Wi-Fi Aware pairing on two iPhones. Promise a simple handoff when both caregivers open Reducer together. Treat unattended sync as an experiment. Keep solo use local and leave servers, accounts and family rosters out of the design.

## The handoff

1. Install through TestFlight. On the phone with the history, tap **Share nearby** and choose a child. Show exactly what will be copied, including past entries, weight and birthday. On the empty phone, tap **Join nearby** instead of creating a child.
2. Choose the nearby phone in Apple’s picker and enter the PIN shown on the first phone. Both caregivers confirm sharing. Show the child's details only over the paired connection. Import the history and rebuild timers locally.
3. Later, one parent logs a dose while the other is away. At handoff they both open Reducer. The phones reconnect automatically, exchange edits and show **Synced with Alex’s iPhone at 8:42 PM** after both have saved the changes. No recurring invitation or export.
4. If the other phone is asleep or away, show **Last synced at 7:15 PM · Open Reducer on both phones to update**. Keep logging available offline. Show pending changes and a retry action. Never mark a log current simply because a peer was discovered.

Start with two phones and one shared child. Keep existing local children separate. Never match by name, silently merge histories or automatically share new children. Let either person stop sharing locally. Explain up front that each phone keeps its copy and removing access cannot recall it. Replacing a phone requires pairing again. This feature provides no cloud backup.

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

A concrete question for App Review is “May an app that never reads HealthKit use private CloudKit and invite-only CKShare to sync a child’s manually entered name, birthday, weight, temperatures and medication doses between two consenting caregivers under 5.1.3(ii)?” A favorable answer would make CloudKit attractive for remote updates. Nearby sync can proceed independently.

## Transport choices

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

## Integrating the log

Keep [FeverStore](../Reducer/FeverStore.swift) as the local source of truth. Its protected, backup-excluded JSON snapshot can hold an initial prototype’s sync metadata in the same atomic write. Preserve decoding of old files. Avoid replacing one phone’s entire snapshot with the other’s.

- Scope the peer association to a shared child UUID. Use the existing [child, fever and entry UUIDs](../Reducer/FeverData.swift). Save each edit with a unique operation ID, originating device sequence and base revision. Exchange missing operations in both directions. Acknowledge only after durable writes, track contiguous sequences and make replay harmless. Keep deletion markers so offline changes cannot resurrect removed entries.
- Test interrupted transfers, concurrent additions, edit versus delete, duplicate-looking doses and competing active fevers. Preserve conflicting versions and ask caregivers to resolve them. Two different entries could describe the same dose. Never silently discard one.
- Keep units, stagger preference, alerts and Live Activities local. Recompute timers from all relevant fever sessions after each merge. Show the last successful exchange beside medication history and at dose entry. When changes are pending or records disagree, prompt caregivers to confirm the last dose together and avoid definitive timing guidance. A successful exchange is a point in time, not a guarantee against later offline edits.
