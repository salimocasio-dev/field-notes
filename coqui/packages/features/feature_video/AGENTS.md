# feature_video

YouTube videos: YouTube's own embedded player, and Coquí's controls under it.

- Kind: Flutter package.
- One package is one lane. Branch: `lane/feature_video/<order number>`.
- The runbook is `../../../AGENTS.md`. Read it first.
- This is the only package that knows YouTube. The app turns it on with one line (`VideoModule` in its module list); the Library opens it only through `VideoRoute`. Removing YouTube means removing that line and the Library's tile, nothing else.

## May depend on

- Coquí packages: `coqui_contracts`, `coqui_wiring`, `coqui_ui`.
- Third party: `material_ui` ^1.11.1, `youtube_player_iframe` ^6.0.4 (YouTube's own player, BSD-3, Android, iOS and web).
- Dev only: `flutter_lints`, `flutter_test` (from the SDK), and `coqui_testing` (the fakes).
- `coqui_testing` goes under `dev_dependencies` only. Tests and `tool/` import it. Nothing under `lib/` does.
- Material widgets come from `package:material_ui/material_ui.dart`. Nobody imports `package:flutter/material.dart`.
- Nothing else. A package that is not listed here is added by a request in `coqui/requests/`, not by you.

## Public surface

- `lib/feature_video.dart` is the one public file. Everything else is under `lib/src/`.
- It exports `VideoModule`: no tab. It answers `VideoRoute(videoId, playlistId)` with the video screen, `PlaylistRoute(playlistId)` with `PlaylistScreen` (falling back to `VideosScreen` for invalid or unrecognized non-YouTube playlist ids), and `VideosRoute()` with the Videos hub (paste a link with Open only, videos suggested for the learner's level, saved shelf). One module answers all three routes, so removing YouTube stays one line.
- Opening any playlist from the Videos hub (suggested card, saved playlist, or pasted playlist link) navigates via `PlaylistRoute(playlistId)` to `PlaylistScreen` first rather than jumping directly to a video; known lists show thumbnails, durations, subtitle tags, and `Start · 1 of N` / `Continue · X of N`, while empty or unknown lists show an `"Open in YouTube"` fallback.
- Playlist place (`PlaylistPlaceStore`) is persisted in `video` storage (`playlist_places`), and both `VideoScreen` and `PlaylistScreen` step back via `nav.back()` so the shell's back stack walks `VideoRoute -> PlaylistRoute -> VideosRoute`.
- Finished videos in a playlist never show check marks or `"Watched"` badges; rows keep 1-based numbering with `"You are here"` only on the current video.
- Saved videos and playlists live in this package's own storage space, `video`. Save/Remove toggles live on the opened video and playlist screens (while the hub keeps Remove on saved rows). They ignore the playlist kill switch. Suggestions on both the hub and Library shelf omit playlists with no videos. Everything the hub shows from the registry goes through `enabledPlaylists()` or `playlistFor()`.
- `createVideoShelfSource` exported from `lib/feature_video.dart` provides the read-only `VideoShelfSource` backed by `kPlaylists` (honoring `enabled` and `kEnablePendingPermissionPlaylists`), saved items, playlist place, and watch progress (`watch_progress`) in `video` storage, with a non-erroring broadcast `changes` stream and non-throwing `shelf`.
- `VideoModule`, `VideosScreen`, `PlaylistScreen`, and `VideoScreen` delegate external `"Open in YouTube"` links to `Services.openExternalUrl` ahead of the clipboard fallback (`defaultOpenExternalUrl`).
- The comprehension score (`TranscriptScorer`) is pure Dart. It counts a word as known once either skill has a right answer; a word only heard is learning, not known. The i+1 count is sentences with exactly one new word (no record).
- The learner's level is read only from a CEFR level progress records (`levelResult['cefr']` or `['level']`). Never assume one: with none, "Suggested for your level" ranks by % known alone.

## Transcripts

- The transcript panel sits under the player, never over it. Lines follow the playback position; tapping a line seeks; transcript words are plain tappable words (highlighted on tap, with no Known/Learning/New word colours or i+1 dots); tapping a word opens a card with its meaning (from the course's Repaso data, when it has one) and no Known/Learning/New status label.
- When a provided (bundled) transcript is available, the panel shows it at once with no buttons. Otherwise it points to YouTube’s CC button for available subtitles, with one `"Generate subtitles"` button (when an enabled `AutoTranscriptProvider` is wired), and a small `"Have your own? Add here"` link. User-added or generated subtitles show `"Replace subtitles"` and `"Remove subtitles"`, with `"Remove subtitles"` opening a below-player `"Remove subtitles?"` confirmation sheet (inline when the player cannot pin) that keeps words already in Repaso.
- The comprehension score (`TranscriptScorer`) still uses `Services.progress` (no record is new, a record never answered right is learning, otherwise known).
- The word card's "Learn this word" adds the word to Repaso through `AddedWordsProgressStore` with the one line it was tapped in, never more of the transcript. A word the course has no meaning for is kept only with one the learner types. Keeping earns no minutes, points or streak. A word Repaso already has shows that instead of the button.
- A word's key trims its edge punctuation (Spanish `¿` and `¡` too) before the language rule.
- With overlapping cues, the current line is the one that started last among those showing.
- A failed playback-position read is ignored; it never breaks the panel. Once the learner has a track, the "no subtitles found" note does not come back for that video.
- The learner pastes or loads a `.srt` or `.vtt` track for any video. It is kept as raw text under `transcript.<videoId>` in the `video` storage space and parsed when read (`parseSubtitles`, pure Dart, never throws).
- A registry transcript (`transcriptAsset`) is used only while its playlist is enabled (`enabled: true` and `kEnablePendingPermissionPlaylists` when pending) and, for `personalUsePendingPermission` playlists, when `kPersonalUseTranscripts` (`--dart-define=COQUI_PERSONAL_TRANSCRIPTS=true`, off by default) is enabled via `allowBundledTranscriptFor` / `bundledTranscriptAssetFor` / `transcriptAssetForVideo`; `VideoScreen` resolves it both inside a playlist route and via `transcriptAssetForVideo` when a known playlist video is opened directly, and `VideoModule` passes `loadBundledTranscript` into `VideosScreen` so hub `% known` scores read allowed bundled tracks. `ccBy`, `licensed`, and learner-imported tracks do not depend on `kPersonalUseTranscripts`, and the learner's own track always wins.
- `AutoTranscriptProvider` is the seam for generated or fetched subtitles, and `kEnableAutoTranscripts` is a one-line kill switch (`false` disables auto-transcripts everywhere while keeping creator-bundled and learner-imported tracks working).
- `YouTubeCaptionTranscriptProvider` fetches YouTube captions on demand for unbundled or pasted videos through `Services.webPages` (`WebPageFetcher`) and a build-time `--dart-define=COQUI_CAPTION_PROXY_URL=...` endpoint (empty by default, zero hardcoded URLs), converts WebVTT/SRT or `json3` to clean WebVTT, caches in `video` storage, and is gated by both `kEnableAutoTranscripts` and `kPersonalUseTranscripts` (`--dart-define=COQUI_PERSONAL_TRANSCRIPTS=true`, off by default) so `VideoModule` wires it on demand (`autoFetchTranscript: false`) when both switches and the proxy URL are enabled. A standalone Cloudflare Worker reference lives in `tool/caption_worker/`.
- `ElevenLabsScribeAutoTranscriptProvider` converts ElevenLabs Scribe word/segment timestamps to WebVTT, caches in `video` storage, retries transient/rate-limit errors, passes `course.language.code` (never hardcoded to Spanish), and stops cleanly on the server-side `$5` testing cap.
- Cost-approval rule: changing the paid transcription backend, raising the `$5` testing cap, or turning auto-transcripts back on after a cost-related disable requires Salim's explicit yes on cost.
- Zero API keys or live HTTP calls live in `feature_video`; network calls go through the injectable `ScribeTranscriptTransport` seam to a server-side proxy configured at build time (`COQUI_SCRIBE_PROXY_URL`).
- Audio sources are restricted to learner-imported local audio/video files or creator-licensed non-YouTube HTTPS URLs (`ScribeAudioSource`), never YouTube captions or IFrame audio.
- When a subtitle line finishes playing continuously, each course word in it is recorded as heard in ProgressStore once per line per viewing (ProgressStore.heard + flush), with nothing shown on the video screen; seeking past a line does not count it. A transcript earns no points or streaks.

## Rules for the player

- YouTube's own embedded player, at least 200 by 200 points, with nothing drawn over it. Its controls, subtitles and logo stay as YouTube shows them.
- The player stays pinned above the scrolling controls, transcript, and queue on tall/normal viewports (`availableAfterHeader >= minPlayerSide + 80`) and shrinks proportionally (`16:9`, `>= 200x200`) on short narrow viewports so the scroll pane always keeps room.
- On sideways phone viewports (`maxWidth > maxHeight && maxHeight <= 600`, where `computeSidewaysMetrics` fits a `>= 200x200` 16:9 player, a `>= 64` pt subtitle strip below the player, and a `>= 240` pt side column), `VideoScreen` switches to `VideoLandscapeLayout`: the player sits on the start side with the active subtitle line centered underneath it (tapping a word pauses playback and opens `TranscriptWordCard` in the side column, closing resumes if it was playing, and tapping the line time replays from that cue), while sharing the same player `GlobalKey` and `TranscriptController` across orientation changes so playback position, cues, open cards, and heard-word tracking continue unbroken.
- When YouTube fails to load (`VideoPlayState.failed`, from `PlayerError`, IFrame script load error, or mobile WebView resource error), a recovery card appears below the player (never over it) with `"Try again"` and `"Open in YouTube"`.
- Coquí's controls sit under the player and drive it through the player API.
- Subtitles are YouTube's own, in any language it has. Nothing here limits them to one language.
- Minutes the video plays count as minutes listened in the background (via `addLearningMinutes`, never marking a streak day); `VideoScreen` does not show a "Counts as listening" UI row or any heard-word counter, mark, or stage.
