# Multi-user storage and resource governance UI

This document describes the current UI behavior for private cloud connections and server resource policies. The backend architecture and security boundaries are documented in the Vaulton repository's `docs/MULTI_USER_STORAGE.md`. The end-to-end validation checklist is in the backend repository's `docs/MULTI_USER_TEST_PLAN.md`.

## Storage locations

Open **Storage → Locations** and select **Add Location**.

- Regular users can connect Google Drive, OneDrive, or Dropbox through the provider authorization flow.
- The app opens the short-lived authorization URL in your browser. Sign in with the provider and approve Vaulton. The callback records the one-time code on the server and tells you to return to the app; the app detects this and finishes the connection automatically. If the browser cannot be opened, the app offers **Enter Code Manually** with a copyable link and code field.
- Local filesystem locations and custom remote endpoints remain administrator-provisioned.
- A cloud connection is private to its owner. Cloud roots never show Share or Manage Sharing actions.
- Editing a cloud connection changes its Vaulton metadata only; provider credentials are write-only and are not re-submitted from the UI.
- Vaulton refreshes access tokens automatically. If refresh fails or the token expires, the location details show a warning and a **Reconnect** action. Reconnect updates the existing root and preserves its points, quotas, and provider files.
- Removing a cloud connection removes its Vaulton registration. It does not delete provider-side files. Provider token revocation is best-effort where supported.

The authorization URL expires after ten minutes. If the API restarts during the flow, start the connection again.

## User resource visibility

Open **Settings → Server Resources → Resource Usage** to view:

- Running and queued jobs for the signed-in account.
- Active API file transfers (streaming uploads/downloads and background copy/move operations) and the account's effective transfer concurrency limit.
- The account's effective concurrent-job limit and pending-job quota.
- Current global running/unfinished job counts and active transfer counts with their server-wide limits.
- The reason work is queued when the API can identify a user limit, global capacity limit, or another repository/job constraint.

Users cannot view another account's job counts or provider connection details.

## Administrator cloud connection rules

Open **Settings → Server Settings → Cloud Connections** (server administrators only).

- **Allow Users To Add Cloud Connections** turns new personal cloud registration on or off. Existing connections keep working and can still be reconnected.
- **Allowed Providers** chooses which of Google Drive, OneDrive, and Dropbox regular accounts may connect. A provider must also be configured on the server before it can be used.
- **Suggested Space** and **Maximum Space** set the default and ceiling for each new cloud connection using preset tiers. Local and custom storage remains administrator-provisioned and is not affected by these rules.

## Transfer quality and live statistics

Open **Settings → Server Settings → Transfer Quality** (server administrators only).

- **Enable Adaptive Sharing** splits the configured global transfer budget between the file uploads and downloads that are active at that moment. New transfers receive a fair share without any administrator action.
- **Sharing Style** chooses between *Balanced* (even split) and *Strict* (keeps extra headroom so new transfers start quickly).
- **Minimum Speed Per Transfer** prevents small transfers from stalling when many are active.

This is application-level shaping inside the API process. It does not change host networking, install a host agent, or require privileged containers. It applies to API uploads and downloads and to reads and writes over the embedded SMB shares. Background backup jobs and Rust VFS copy/move keep their own configured limits, and the two schedulers do not share a single aggregate bucket.

**Settings → Server Resources → Resource Usage** now shows measured bytes per second for your account and the server, plus the current fair-share budget per transfer.

## Administrator resource management

Open **Settings → Server Settings → Resource Governance**.

- **View Usage** displays per-user running/queued job counts and active API file transfers.
- **User Overrides** selects a user and sets per-user concurrent-job, pending-job, concurrent-file-transfer, and bytes-per-second limits. Leave a value blank to inherit the server default; enter 0 for unlimited.
- **Operational Limits** configures global unfinished-job capacity, per-user pending-job defaults, global concurrent jobs, default per-user concurrency, global/per-user file-transfer concurrency, and global/per-user transfer bandwidth.
- Bandwidth policies apply to API streaming uploads/downloads and Rust VFS background copy/move operations. The UI also shows the effective per-user and global bandwidth limits under Settings → Server Resources → Resource Usage.

These are cooperative application-level limits, not OS-enforced CPU or memory quotas. API streaming and Rust VFS transfers use separate pacing schedulers, so simultaneous activity across both paths is not governed by one combined aggregate bucket. Backup/restore/check jobs and ordinary OpenDAL provider operations are not yet byte-rate shaped or protected by provider-account-specific request budgets.

## Known UI limitations

- When a device cannot open a browser, the user still falls back to copying the one-time callback code into the initiating Vaulton session.
- The UI exposes refresh failures and expired-token state with an in-place reconnect action. Provider-specific consent and refresh behavior still needs live integration testing.
- Microsoft token revocation must be completed from the provider account's app-consent settings.
- Resource usage shows active operation counts and configured bandwidth limits, not per-transfer throughput or measured CPU/memory.


## API request protection

The administrator can configure a general API request budget per authenticated Identity account (and per client IP before sign-in) under Administration → Configuration → API Rate Limits. The default is 1,200 requests per 60 seconds. Authentication and message-specific limits remain separate. This is an HTTP request-rate guard, not a bandwidth shaper or a CPU/memory quota; a single long-running transfer still counts as one request.
