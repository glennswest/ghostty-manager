# Changelog

## 0.2.0 — 2026-07-18

- Per-window action submenu: **Focus / Restart / Close Window** (plus per-tab focus).
- **Restart**: closes a window and recreates it in the same directories and the same on-screen frame, typing `claude -c` into any tab that had a claude session running. Exact-position restore uses the Accessibility API (falls back to default placement when not granted).

## 0.1.0 — 2026-07-17

Initial release.

- Menu bar list of Ghostty windows with working directories and `✳` claude badges; click to focus (tab submenus for multi-tab windows).
- Snapshot every 30 s to `~/Library/Application Support/GhosttyManager/snapshot.json`; boot-time-keyed restore on first launch after reboot, typing `claude -c` where claude was running.
- Tile Grid / Cascade arrangement via the Accessibility API.
- Launch at Login via `SMAppService` (`--register-login` / `--unregister-login` CLI flags).
