## What I need

Pass `imageUrl: bookImageUrl` from `deferredWords` in `coqui/app/lib/src/modules.dart` to `WordsModule`, matching `deferredReview`:

- Add `required String Function(String path) bookImageUrl` to `deferredWords(...)`.
- Forward `bookImageUrl` from `coquiModules(...)` into `deferredWords(_wordsPart, bookImageUrl: bookImageUrl)`.
- Construct `words_feature.WordsModule(imageUrl: bookImageUrl)`.

## Why

`feature_words` now renders dedicated `word_assets/<slug>.png` word pictures through `WordsModule(imageUrl: ..., imageProvider: ...)` instead of `Services.pictures` (`ScenePictures`). Passing `bookImageUrl` from `app` ensures `WordsTab`, `WordSheet`, and `AddWordSheet` resolve `libros/word_assets/<slug>.png` using the shell's configured historia base URL (including on web/mobile builds and tests) just like `ReviewModule`.

## What I am using meanwhile

`WordsModule` defaults `imageUrl` to `defaultWordImageUrl` (`'libros/$path?v=39'`) and `imageProvider` to `networkWordImage` (`NetworkImage`), matching `ReviewModule` / `CheckModule`.

## Order and branch

#1424, `lane/feature_words/1424`.
