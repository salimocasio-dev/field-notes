# 1791 next-feature-video needs next-app: video bleed layout

## What I need

In `coqui-next/apps/coqui/src/modules/parts/video.tsx`, add `layout: { bleed: true }` to `videoModule`, so the Videos, Playlist and Video routes get the whole window instead of the shell's narrow column.

## Why

Order #1791 (VP09 Visual Parity: Video shelf and caption player). The Flutter screens cap their own column at 720 px: `videos_screen.dart` line 237, `playlist_screen.dart` line 197 and `video_screen.dart` line 801. In the Next app the shell's `.coqui-screen` rule in `apps/coqui/src/app.css` caps every module at `max-inline-size: 480px` unless the module asks for `bleed`. So on a desktop window the video screens are 480 px wide instead of up to 720 px, and the sideways (phone landscape) layout cannot get the full window width.

## What I am using meanwhile

The video package measures the container it is given (a `ResizeObserver` on the screen's host) and caps its own column at 720 px. It draws correctly at 480 px until the shell change lands, and uses the full window as soon as `bleed` is set. Its visual harness mounts the screens in a full-width slot to show the bleed case.

## Order and branch

Order #1791, branch `lane/next-feature-video/1791`. The next-app lane belongs to VP02 (#1784), which would make the one-line change.
