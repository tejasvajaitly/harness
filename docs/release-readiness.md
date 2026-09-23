# Release readiness

The workout app is structurally ready for additional health domains, but the following items must be completed before a public release.

## Release blockers

- **Account deletion:** SMS OTP creates a Stytch account, so the app must provide an easy-to-find account deletion flow. Deletion requires an authenticated backend endpoint using the Stytch secret; it cannot be implemented safely in the iOS client. The endpoint must delete the Stytch user and the app must then remove that user's local SwiftData store.
- **Public backend access:** `harness-api/src/middleware/verifyStytch.ts` currently requires every user ID or phone number to be present in an environment allowlist. Keep this for private testing, but make it an explicit environment-controlled mode before onboarding public users.
- **Privacy disclosure:** publish a privacy policy and disclose that workout titles, exercise descriptions, and routine-edit instructions are sent to the AI backend. Confirm the backend's retention and logging behavior.

Apple account deletion guidance: <https://developer.apple.com/support/offering-account-deletion-in-your-app>

## Adding health data

- Use HealthKit as the source of truth for data it already owns, especially steps, body mass, and body composition. Query current values instead of permanently duplicating imported samples in SwiftData.
- Request each HealthKit permission when the person enters the related feature, not during initial app launch or workout onboarding.
- Keep app-owned records such as supplement logs, food notes, routines, exercises, and sets in SwiftData. Store source identifiers when a local record is also written to HealthKit so it can be reconciled without duplication.
- Add the HealthKit capability and purpose strings only when the first HealthKit feature ships. A privacy policy is required.

Apple HealthKit guidance: <https://developer.apple.com/documentation/healthkit/protecting-user-privacy>

## Expansion rules

- Put each new domain in its own feature and model files. Do not add steps, nutrition, weight, or supplements to `AssistantHomeView`.
- Introduce the next `VersionedSchema` before changing persisted workout models or adding persisted health models.
- Bump the backup format deliberately whenever the persisted schema changes, preserve decoding for supported older backups, and extend the round-trip check.
- Keep data entry usable without AI. AI may name, summarize, or propose changes, but saving always remains an explicit local action.
