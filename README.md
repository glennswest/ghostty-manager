# Ghostty Manager

Native macOS menu bar app that tracks, restores, and arranges [Ghostty](https://ghostty.org) terminal windows.

## What it does

- **Menu bar window list** — every open Ghostty window with its working directory; entries with a running `claude` session are badged `✳`. Click an entry to focus that window; each entry has an action submenu (**Focus / Restart / Close**, plus per-tab focus).
- **Restart a window** — closes it and recreates it in the same directories and the same on-screen position, typing `claude -c` into any tab that had a claude session (resumes it). Exact-position restore needs the Accessibility permission; without it the window still restarts, just at a default position.
- **Workspaces** — hierarchical, named sets of correlated projects (e.g. `Storm` → stormcos + stormvisor-guest + a `Block` subgroup of stormblock/stormblock-csi). The **Workspaces** menu lists each group; **Open All** opens every project under it (recursively), one window each, tiled into a cluster, resuming `claude -c`. Defined in `~/Library/Application Support/GhosttyManager/workspaces.json` (seeded on first run, hand-editable via **Edit workspaces.json…**). Per-group / per-project overrides for claude mode (`-c` / `fresh` / `none`) and layout (`tiled` / `none`); projects resolve under `baseDir` or an explicit `path` for other trees.
- **Reboot restore** — snapshots all windows (directory, tabs, claude state) every 30 s. On the first launch after a reboot it reopens every window in its directory, and where claude was running it types `claude -c` to resume the session.
- **Arrange** — Tile Grid / Cascade for all Ghostty windows (uses the Accessibility API).
- **Launch at Login** — toggle in the menu (native `SMAppService`, no launchd plists).

## How it works

- Window control and enumeration use Ghostty's AppleScript dictionary (Ghostty ≥ 1.3), sent in-process via `NSAppleScript` — Apple Events are the only window-control IPC Ghostty exposes on macOS.
- Claude detection is native process inspection: `sysctl KERN_PROC_ALL` for the full process table (Ghostty spawns shells through root-owned `/usr/bin/login`, which per-user APIs can't see), then `proc_pidpath`/`proc_pidinfo` to identify claude descendants and shell working directories. The claude CLI's versioned binary is literally named after its version (e.g. `versions/2.1.212`), so identification is by executable path, not process name.
- Snapshots persist to `~/Library/Application Support/GhosttyManager/snapshot.json` with the boot time (`kern.boottime`); a snapshot from a previous boot triggers restore. When Ghostty isn't running the last snapshot is kept, so an orderly shutdown (Ghostty quits first) doesn't erase the state to restore.

## Build & install

```sh
./build.sh                                  # builds dist/Ghostty Manager.app (ad-hoc signed)
cp -R "dist/Ghostty Manager.app" ~/Applications/
open ~/Applications/Ghostty\ Manager.app
"$HOME/Applications/Ghostty Manager.app/Contents/MacOS/GhosttyManager" --register-login
```

Permissions on first use:
- **Automation** ("control Ghostty") — prompted automatically at first snapshot.
- **Accessibility** — prompted when first using Arrange; grant in System Settings → Privacy & Security → Accessibility.

Recommended Ghostty config (`window-save-state = never`) so macOS state restoration doesn't duplicate what this app restores.

## Requirements

- macOS 13+, Ghostty 1.3+ (AppleScript support).
- Restored claude sessions resume via `claude -c` (most recent conversation in that directory).

## Version

0.3.0
