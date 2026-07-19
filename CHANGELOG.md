# Changelog

## 0.3.0 — 2026-07-19

- **Workspaces**: hierarchical, named sets of correlated projects, defined in `~/Library/Application Support/GhosttyManager/workspaces.json` (seeded on first run, hand-editable). A **Workspaces** submenu lists each group; **Open All** opens every project under it (recursively), one window each, tiled together as a cluster, resuming `claude -c` by default. Groups nest via `groups`; per-group / per-project overrides for `claude` (`-c` / `fresh` / `none`) and `layout` (`tiled` / `none`). Individual projects can be opened (or focused, if already open) from the group submenu; `●`/`○` marks which are already open. Projects resolve under `baseDir` or via an explicit `path` for other project trees.

## 0.2.0 — 2026-07-18

- Per-window action submenu: **Focus / Restart / Close Window** (plus per-tab focus).
- **Restart**: closes a window and recreates it in the same directories and the same on-screen frame, typing `claude -c` into any tab that had a claude session running. Exact-position restore uses the Accessibility API (falls back to default placement when not granted).

## 0.1.0 — 2026-07-17

Initial release.

- Menu bar list of Ghostty windows with working directories and `✳` claude badges; click to focus (tab submenus for multi-tab windows).
- Snapshot every 30 s to `~/Library/Application Support/GhosttyManager/snapshot.json`; boot-time-keyed restore on first launch after reboot, typing `claude -c` where claude was running.
- Tile Grid / Cascade arrangement via the Accessibility API.
- Launch at Login via `SMAppService` (`--register-login` / `--unregister-login` CLI flags).
