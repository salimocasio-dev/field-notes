# feature_review: rename its local Noche lesson parts with a `Local` prefix

## What I need

In `coqui/packages/features/feature_review` (lib, test and tool), rename the 15 classes below by prefixing `Local` (for example `NocheWordTile` becomes `LocalNocheWordTile`):

`NocheLessonFrame`, `NocheLessonCloseButton`, `NocheLessonSoundButton`, `NocheReviewDashes`, `NochePictureChoice`, `NocheWordTile`, `NocheSpeakerTile`, `NocheTileTray`, `NocheCheckBadge`, `NocheWrongBadge`, `NocheNumberBadge`, `NocheTouchSign`, `NocheStreakChip`, `NocheRoundSpeaker`, `NocheSmallLevelBars`.

From the repo root:

```
grep -rlE '\b(NocheLessonFrame|NocheLessonCloseButton|NocheLessonSoundButton|NocheReviewDashes|NochePictureChoice|NocheWordTile|NocheSpeakerTile|NocheTileTray|NocheCheckBadge|NocheWrongBadge|NocheNumberBadge|NocheTouchSign|NocheStreakChip|NocheRoundSpeaker|NocheSmallLevelBars)\b' coqui/packages/features/feature_review | xargs perl -pi -e 's/\b(NocheLessonFrame|NocheLessonCloseButton|NocheLessonSoundButton|NocheReviewDashes|NochePictureChoice|NocheWordTile|NocheSpeakerTile|NocheTileTray|NocheCheckBadge|NocheWrongBadge|NocheNumberBadge|NocheTouchSign|NocheStreakChip|NocheRoundSpeaker|NocheSmallLevelBars)\b/Local$1/g'
```

then `cd coqui && dart format packages/features/feature_review`. Nothing else changes: no behaviour, no moved file, no new export.

The files that name them today (25):

- `coqui/packages/features/feature_review/lib/src/ui/block_layout.dart`
- `coqui/packages/features/feature_review/lib/src/ui/level_check_screen.dart`
- `coqui/packages/features/feature_review/lib/src/ui/noche_lesson_parts.dart`
- `coqui/packages/features/feature_review/lib/src/ui/repaso_game_areas.dart`
- `coqui/packages/features/feature_review/lib/src/ui/repaso_screen.dart`
- `coqui/packages/features/feature_review/lib/src/ui/repaso_unavailable.dart`
- `coqui/packages/features/feature_review/test/arabic_language_test.dart`
- `coqui/packages/features/feature_review/test/level_check_pictures_test.dart`
- `coqui/packages/features/feature_review/test/level_result_screen_test.dart`
- `coqui/packages/features/feature_review/test/level_screen_test.dart`
- `coqui/packages/features/feature_review/test/noche_static_test.dart`
- `coqui/packages/features/feature_review/test/repaso_added_words_test.dart`
- `coqui/packages/features/feature_review/test/repaso_done_screen_test.dart`
- `coqui/packages/features/feature_review/test/repaso_fixes_test.dart`
- `coqui/packages/features/feature_review/test/repaso_meaning_test.dart`
- `coqui/packages/features/feature_review/test/repaso_picture_loading_test.dart`
- `coqui/packages/features/feature_review/test/repaso_pictures_policy_test.dart`
- `coqui/packages/features/feature_review/test/repaso_say_card_test.dart`
- `coqui/packages/features/feature_review/test/repaso_screen_test.dart`
- `coqui/packages/features/feature_review/test/review_motion_test.dart`
- `coqui/packages/features/feature_review/test/support/lab.dart`
- `coqui/packages/features/feature_review/test/support/repaso_screen_rig.dart`
- `coqui/packages/features/feature_review/tool/meaning_shots_test.dart`
- `coqui/packages/features/feature_review/tool/noche_shots_test.dart`
- `coqui/packages/features/feature_review/tool/picture_shots_test.dart`

## Why

Story 1134 promotes the same 15 pieces into `coqui_ui`, under the same class names, and exports them from `coqui_ui.dart`. About 26 feature_review files import both `noche_lesson_parts.dart` and `package:coqui_ui/coqui_ui.dart` without a prefix, so once coqui_ui exports these names every one of them gets an ambiguous-import error. Renaming the local copies first removes the clash. This must merge before 1134.

## What I am using meanwhile

Nothing: coqui_ui does not export the names yet, so feature_review builds as it is. The 1134 branch was proven green by applying this exact rename in the working tree (never committed).

## Order and branch

Prerequisite of 1134. Lane: `lane/feature_review/<its own order number>`. Merge it before `lane/coqui_ui/1134`.
