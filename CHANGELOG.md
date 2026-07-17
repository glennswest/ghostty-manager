# Changelog

## 0.1.0 — 2026-07-17

Initial release.

- Menu bar list of Ghostty windows with working directories and `✳` claude badges; click to focus (tab submenus for multi-tab windows).
- Snapshot every 30 s to `~/Library/Application Support/GhosttyManager/snapshot.json`; boot-time-keyed restore on first launch after reboot, typing `claude -c` where claude was running.
- Tile Grid / Cascade arrangement via the Accessibility API.
- Launch at Login via `SMAppService` (`--register-login` / `--unregister-login` CLI flags).
