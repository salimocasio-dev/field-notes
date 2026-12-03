# 767: content needs feature_check: word asset pictures

## What I need

`CheckPictureBox` in `feature_check` (`lib/src/ui/check_runner_chrome.dart`) should draw `libros/word_assets/<slug>.png` for a picture path that `WordPictureEntry.isValidAssetPath` accepts.

Today it only resolves a review word through `CourseCatalog.pairFor`, or a scene id through `PictureSource`. A `word_assets/` path draws an empty box.

## Why

Speaking Task 2 in `content/check/es/level_check_form1.json` uses the dedicated drawings `word_assets/familia.png` and `word_assets/parque.png`, in the same path form as the A1 stage exam. Story scenes may not be reused as pictures, so these drawings are the only allowed pictures.

This is needed before #696 opens the level check in the app. The A1 exam (#700) needs it too.

## What I am using meanwhile

Nothing. The content is correct, and the picture box stays empty until this lands.

## Order and branch

- Story: #767, needed by #696 and #700
- Branch: `lane/content/767`
