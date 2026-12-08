# feature_review: use coqui_ui's Noche lesson pieces

## What I need

After 1134 merges (the `Local` rename already landed in #1161), replace each `Local*` copy in `coqui/packages/features/feature_review/lib/src/ui/noche_lesson_parts.dart` with the piece of the same name (without `Local`) from `package:coqui_ui/coqui_ui.dart`, and delete the copy. Keep `NocheItemTransition` and `NocheRiseIn` in that file: they were not promoted.

| Local copy | coqui_ui |
| --- | --- |
| `language: Language?` (on the frame and the word tile) | `textDirection:`, `script:`, `locale:` taken from `LanguageLayout` (`uiTextDirection`, `script`, `uiLocale`); `script` defaults to `'Latn'` |
| `nocheLessonTopBar`, `nocheLessonColumnMax`, `nocheLessonFootReserve`, `nocheLessonStartDisc`, `nocheLessonBorder` | `NocheLessonFrame.topBar`, `.columnMax`, `.footReserve`, `.startDisc`, `.border` |
| `nocheBadgeSize`, `nocheBadgeInset`, `nocheBadgeRing` | `NocheBadge.size`, `.inset`, `.ring` |
| `Key('review-close-button')` | `NocheLessonFrame.closeKey` |
| `ValueKey('review_dash_$i')`, `review_dash_fill_$i` | `NocheReviewDashes.dashKey(i)`, `NocheReviewDashes.fillKey(i)` |
| `ValueKey('choice_right_ring')` | `NochePictureChoice.rightRingKey` |
| `ValueKey('review_replay_arrow')` | `NocheRoundSpeaker.replayArrowKey` |
| `ValueKey('review_level_bars')`, `review_level_bar_$i` | `NocheSmallLevelBars.defaultKey`, `NocheSmallLevelBars.barKey(i)` |
| `shake:` on the word tile | dropped (Noche never shakes) |
| `ReviewMotion.dashFillDelay` | `NocheReviewDashes.fillDelay` |
| `ReviewMotion.touchSignCycle` | `NocheTouchSign.cycle` |
| `ReviewMotion.speakerPulseCycle` | `NocheRoundSpeaker.pulseCycle` |
| private touch icon path data | `NocheIcons.touchApp` |

Update feature_review's tests that look up the old keys. Then lower the `noche_lesson_parts.dart` entry in `coqui/tool/file_size_ratchet.json` to the new line count. That is a ratchet shrink, which a lane branch may do; if the check asks for CODEOWNERS on that path, ask for it as a shrink only.

## Why

Story 1134 promoted these pieces so that one copy is kept, in the design package, with gallery pictures and goldens.

## What I am using meanwhile

The `Local*` copies in `noche_lesson_parts.dart`.

## Order and branch

Follow-up to 1134 (branch `lane/coqui_ui/1134`). Lane: `lane/feature_review/<its own order number>`. Merge after 1134.
