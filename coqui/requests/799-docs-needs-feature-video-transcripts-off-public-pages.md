# Request: personal-use transcripts off on the public site, on in Salim's own build

## What I need

In `feature_video`:

1. One build-time switch, off by default, for the bundled transcripts of playlists that are `personalUsePendingPermission`, for example `const bool kPersonalUseTranscripts = bool.fromEnvironment('COQUI_PERSONAL_TRANSCRIPTS')`. When it is off, `VideoItem.transcriptAsset` is not read for those playlists and the video opens as one with no text. Playlists that are `ccBy` or `licensed`, and transcripts a learner imports, do not depend on it.
2. The live caption fetcher (`YouTubeCaptionTranscriptProvider`) also stays off when the switch is off, even if `COQUI_CAPTION_PROXY_URL` is set.
3. Salim's own test build turns both on with `--dart-define=COQUI_PERSONAL_TRANSCRIPTS=true`. The public site's build does not pass it.
4. Tests for both values of the switch.

## Why

Salim's Dec 3, 2026 ruling, recorded in `docs/proyecto/29-youtube-playlists-transcripts.md`: the transcripts stay for personal use (`#713`), and they are off on public GitHub Pages until the repo and site are private (`#76`). On `main` today `kEnablePendingPermissionPlaylists` is `true` and there is no switch for transcripts alone, so a public build shows them.

The switch stops the app from showing them. The `.vtt` files are still in the public repo and in the web build's assets until `#76`.

## What I am using meanwhile

Nothing. Page 29 says the ruling and that the code does not follow it yet.

## Order and branch

- Order: `#799`
- Branch: `lane/docs/799`
