# feature_town needs coqui_ui TownCaptionWord natural width and syllable support

## What I need

Update `TownCaptionWord` in `coqui_ui` (`lib/src/town_word_bubble.dart`) so it:
1. Removes the `minWidth: TownHud.captionWordHeight` (`44px`) constraint while keeping `minHeight: TownHud.captionWordHeight` (`44px`) and uniform `EdgeInsetsDirectional.symmetric(horizontal: 3.5)` padding so short words (`y`, `a`, `de`, `¿`) do not have uneven wide gaps.
2. Supports optional progressive syllable highlighting inside a single non-wrapping token (e.g. `Ma — mi?` via `Text.rich` / `TextSpan`s) so em-dash syllable chunks never wrap with orphan `—` tokens.

## Why

In `feature_town` (`RoomCaptionCard`), `TownCaptionWord` enforced `minWidth: 44`, causing short words to appear unevenly spaced across lines, and em-dash syllable strings split into separate `TownCaptionWord` chips (`Ma`, `—`, `mi?`), breaking dictionary lookups and causing orphan em-dash line wraps.

## What I am using meanwhile

`feature_town` (`lib/src/room/room_caption_card.dart`) defines a local `RoomCaptionWord` widget backed by `Pressable` from `coqui_ui` with `minHeight: TownHud.captionWordHeight`, natural horizontal width, `EdgeInsetsDirectional.symmetric(horizontal: 3.5)` padding, and `Text.rich` syllable highlighting over grouped `TownCaptionToken`s.

## Order and branch

Issue #1305 on branch `lane/feature_town/1305`.
