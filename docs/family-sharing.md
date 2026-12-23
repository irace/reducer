# Sharing a fever log

**Proposal** — Pair two phones once. From then on, opening Reducer shows the same log on both phones, even when the other caregiver is away. Keep solo use entirely local.

## What the two parents do

1. Your wife installs Reducer through TestFlight. The empty screen offers **Join a shared log** alongside adding a child. She can skip setup and open an invitation later.
2. On your phone, tap **Share log**. A preview lists the children, says that all past entries and future updates for those children will be shared, and explains that both people can edit. Send a private invitation through Messages.
3. She opens it on the phone with Reducer installed and taps **Join**. You confirm the matching words shown on both phones, in person or by voice. Her dashboard opens with the history and current timers. No profile, password, contact import, or duplicate child setup.

The extra confirmation prevents a forwarded link from silently granting access. For parents in the same room, use **Scan code** to exchange the invitation directly. If a link arrives before installation, the landing page tells her to reopen it after installing. Keep the TestFlight install link separate from authorization to read the log.

Start with one shared log and two devices. Ask explicitly before adding a new child to the shared log. If both phones already have entries, preserve the recipient’s local log separately and offer a switcher. Never match children by name or silently combine dose histories. Make the active log obvious.

## Why installation alone falls short

I found no public Apple API for a general-purpose app to discover which other installations belong to the same iCloud family. [StoreKit Family Sharing](https://developer.apple.com/documentation/storekit/supporting-family-sharing-in-your-app) shares purchases and gives people separate transactions. It supplies no household roster or authorization to read another person’s records. Changes to Apple Family Sharing would not remove access here.

[CloudKit private sharing](https://developer.apple.com/documentation/cloudkit/ckshare/participant) would otherwise be a close fit. Apple manages invitations, acceptance and permissions. But [App Review Guideline 5.1.3(ii)](https://developer.apple.com/app-store/review/guidelines/#health-and-health-research) prohibits storing personal health information in iCloud. Treat named children’s weights, fevers, temperatures and medication histories as covered, even without HealthKit. [Section 2.2](https://developer.apple.com/app-store/review/guidelines/#beta-testing) extends the guidelines to TestFlight. Do not assume encryption creates an exception.

Before building a service, ask App Review specifically whether a private, invite-only CKShare containing these manually entered records is permitted. If Apple confirms this use, prefer [one shared CloudKit zone](https://developer.apple.com/documentation/cloudkit/ckrecordzone/share) per log with Apple’s invitation UI and revocation. Keep the local sync design below. That route removes the custom service and pairing protocol. It still requires an invitation.

## Smallest independent design

Share a log, with no family tree or user directory. A phone generates a device key in the Keychain. A small managed service stores an opaque log ID, authorized device public keys and roles, encrypted changes with a sequence number, and optional push tokens. The first phone owns the log and can revoke the second. This is an access list per log. It cannot answer who is related to whom. The service still sees metadata such as timing and device associations.

- **Pairing.** Use an established, reviewed end-to-end encrypted pairing implementation. Bind confirmation to both device keys and this invitation. Invitations expire quickly, are single-use, and reveal no child details or decryption key. Link previews must not consume them. Release the wrapped log key only after owner approval. Require authenticated device requests and enforce permissions on the service.
- **Delivery.** Persist edits and an outgoing queue together before showing success. Retry by operation UUID. Fetch changes after the last applied sequence on launch, foreground, reconnect and manual refresh. Keep an active connection while viewing the log. Use a generic [background push](https://developer.apple.com/documentation/usernotifications/pushing-background-updates-to-your-app) as a hint. iOS may delay or drop it. Never include health data in pushes, URLs, analytics or service logs.
- **Leaving and loss.** Show paired devices, last contact, remove, leave and delete controls. Revoke server access immediately and rotate keys for future writes. Clear the removed phone’s shared cache and timers when it learns of revocation. Previously copied data cannot be recalled. A replacement phone needs re-pairing. Allow planned ownership transfer while both phones work. If the owner is lost, the remaining caregiver can start a fresh log from the last available copy. Losing both keys loses the history. Disclose this before enabling sharing.
- **Operations.** Budget for service availability, abuse limits, encrypted storage retention and deletion, and support for lost phones. Review the provider, pairing design, privacy disclosures and consent for sharing children’s health data before using real records. No accounts does not eliminate these responsibilities.

If operating any service is a hard limit and Apple declines, offer nearby sync while both apps are open. This misses the key case where one parent logs a dose at home and the other checks from work.

## Changes inside Reducer

[FeverStore](../Reducer/FeverStore.swift) currently writes a protected, backup-excluded JSON snapshot. Keep that path for solo use. For sharing, migrate a copy into a protected, backup-excluded transactional local store. Verify IDs and counts before switching, allow rollback on failure, and make retries idempotent. Keep the observable store interface. Never upload a whole snapshot on every edit.

Use the existing [Child, Fever and FeverEntry UUIDs](../Reducer/FeverData.swift) as record IDs. Include parent IDs, base revisions and deletion markers. Concurrent additions survive independently. Flag conflicting changes to the same dose, edit versus deletion, possible duplicate doses, or competing active fevers for review. Preserve both versions. Do not silently pick a winner or discard similar entries.

Keep units, stagger preference, notification permissions and Live Activities local. Recompute timers from the merged history across fever sessions on each device. Recheck scheduled alerts after edits, deletions and revocation. A locked or suspended phone may still show an older reminder.

**A sync timestamp cannot prove that the other phone has uploaded everything.** Show pending edits, last successful refresh, and unresolved conflicts next to medication history. Refresh when opening dose entry and recheck before saving. If the history may be incomplete, allow recording what was given, suppress definitive next-dose guidance and prompt caregivers to check with each other. Even online, two people can act at once.

## First experiment and release criteria

Use two physical phones, separate Apple Accounts and synthetic data. Start with a single child, one existing fever and one dose. Prove invitation, initial import, a new entry in each direction over separate networks, and revocation before expanding the UI.

- A clean install can join without creating a child. Reopening an accepted invite creates no duplicate. Expired, forwarded without approval, and revoked invites grant no access.
- With both apps active, target updates within five seconds on a healthy connection. With pushes disabled, reopening fetches missed changes.
- Log different entries offline on both phones, restart, reconnect and retry. Both survive exactly once. Conflicting dose edits remain visible until resolved.
- Confirm a remote correction updates history, alerts and Live Activities. Simulate stale data and a lost phone. Verify removal blocks future reads and writes and leaves solo data intact.
