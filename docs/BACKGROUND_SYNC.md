# Background sync agents

- **Desktop:** `SyncSchedulerHost` wraps the app shell (not the Sync page) and runs `SyncAgent`.
  The agent reconciles due profiles every 30 s and attaches recursive filesystem watchers to
  enabled path-based sources, debouncing changes for 4 s before a reconcile. Leases in
  `sync_service.dart` prevent the UI, scheduler and another process/isolate from overlapping.
  Closing the Sync page or minimizing the window leaves the agent running; quitting the desktop
  process stops it, and the next launch resumes from persisted schedules/manifests.
- **Mobile:** WorkManager remains the background runner (`background_api.dart` /
  `configureSyncSchedules`) with SAF sources. Uploads of 4 MiB+ use the resumable API session so a
  killed worker retries from the last acknowledged offset instead of restarting a large file.
- **Headless/integration reuse:** `sync_core.dart` has no widgets or I/O and `SyncAgent` takes an
  injected reconcile callback, so daemon/integration hosts can drive the same planner, lease and
  manifest code. A future native tray wrapper only needs to keep the engine process alive.
- **Tests:** `test/features/sync/sync_agent_test.dart` covers lifecycle, overlap coalescing,
  timer ticks, watcher debounce and clean stop; `sync_core_test.dart` covers pure scheduling and
  lease rules.
