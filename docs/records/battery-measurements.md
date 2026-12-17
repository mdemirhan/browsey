# Battery: what was measured

The measurements behind [state/battery.md](../state/battery.md), which keeps what the app does in the background and why.

## Idle and busy folders, 2026-10-31

A release build with its own `--user-data-dir`, one window on a folder, 60 s per sample, CPU time from `ps` and power from `top`.
The Mac was busy with other work, so small differences mean nothing.
A hidden window then did the same work as these visible ones, as the watcher didn't look at visibility.
Since 2026-12-12 the watches of a window that can't be seen pause after 1.5 s (the folder watcher's row in state/battery.md).

| Folder watcher latency | Subfolder activity | App CPU per minute | `top` power |
|---|---|---|---|
| 0.05 s | None | 0.39 s | 0.6 |
| 0.05 s | 10 writes a second | 0.38 s | 0.6 |
| 0.25 s | None | 0.37 s | 0.3 |
| 0.25 s | 10 writes a second | 0.37 s | 0.6 |
| 0.05 s | 200 files touched in a tight loop | 1.66 s | 2.7 |
| 0.25 s | 200 files touched in a tight loop | 0.92 s | 1.8 |

Reading the details of 20,000 selected files took under 0.9 s once, in a debug build.

## A window coming back, 2026-12-12

On a 20,000-picture folder in Previews, a window's return checked 55 to 90 previews again with the full refresh it had before, and none with the read once its folder's watch runs again.
