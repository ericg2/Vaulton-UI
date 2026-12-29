# Workflow Builder UI Implementation Notes

The authoritative cross-repository architecture and execution requirements live in [Vaulton/docs/ORCHESTRATION_AND_IMPROVEMENTS.md](https://github.com/ericg2/Vaulton/blob/main/docs/ORCHESTRATION_AND_IMPROVEMENTS.md). Read that document and both repositories' `AGENTS.md` files before implementing this UI work.

## Product direction

Build a visual **Workflows** feature in Vaulton-UI that lets users assemble supported Vaulton operations into a graph. The user should be able to make independent tasks run in parallel and dependent tasks run sequentially, then run the workflow manually or on a schedule. Example: copy/sync to Cloud A and Cloud B in parallel, then back up the resulting repository, then check the snapshot.

This is distinct from the existing client-local Folder Sync feature. Preserve all existing Sync profiles, manifests, scheduling, background behavior, plan/apply safety, and platform limitations. Do not move local folder sync into the server workflow engine or imply that a desktop/mobile local folder is available to a server-side workflow.

## UI implementation expectations

- Add a discoverable Workflows destination, list, create/edit builder, validation/preview, run history, and run detail.
- Use a drag-and-drop graph/canvas on desktop with clear dependency connectors and visible parallel branches. On mobile, provide accessible non-drag alternatives to add nodes and set dependencies.
- Use a task palette for backend-supported node types. Node configuration belongs in a focused inspector and should reuse existing root, Data Point, and Repository selectors.
- Show execution order, parallel groups, destructive scope, destination names, schedule, and overlap behavior before saving or running.
- Provide concise node states (waiting, ready, running, retrying, succeeded, failed, skipped, cancelled), meaningful progress where available, durations, attempts, and links to existing child jobs.
- Include accessible keyboard navigation, semantics, focus behavior, and screen-reader labels for graph actions.
- Do not ship a decorative prototype. Controls must call real API endpoints or be explicitly disabled with a clear explanation until backend support exists.
- Use the existing API client, Riverpod patterns, navigation, theme, and shared widgets. Keep feature code under `lib/features/workflows/` unless existing conventions suggest otherwise.
- Keep cards concise; put detailed logs and diagnostics behind a detail view or expansion.
- Use Title Case for short UI labels and sentence case for explanatory copy.
- Test desktop and mobile layouts at 320, 390, 768, and 1280 logical pixels; add graph interaction, dependency validation, loading/empty/error, cancellation, and run-state tests.
- Run `dart format`, `flutter analyze`, and `flutter test`; build relevant targets where available. Report exact outcomes.
- Do not add new dependencies for graph rendering until evaluating maintenance, platform support, accessibility, and licensing. Prefer a small dependable abstraction over a heavyweight canvas dependency.

## Implementation sequence

1. Inspect existing navigation, root/repository/data selectors, API client conventions, job details, schedule picker, and test harness.
2. Agree API contracts with the backend implementation; do not invent endpoints or duplicate server validation.
3. Build list and run detail against real API models.
4. Implement graph editing, persistence, validation preview, and accessible mobile alternatives.
5. Add scheduling, templates, and polished empty/loading/failure states.
6. Run full UI tests and relevant platform builds; visually inspect supported desktop/mobile targets when possible.

## Agent execution discipline

Commit every coherent UI change after inspecting its diff and running focused tests. Push commits to `main` when permitted. Continue useful work while execution budget remains; do not stop after a plan if implementation can proceed. Do not send routine status messages. Ask only for genuine blocking decisions. Preserve all existing Sync and backup behavior.
