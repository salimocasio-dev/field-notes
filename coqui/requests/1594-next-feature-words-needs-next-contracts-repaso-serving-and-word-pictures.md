## What I need

1. Port `repaso.dart` (`REPASO_GAMES`, `RepasoGame`, `isScoredRepasoGame`, `needsMeaningRepasoGame`, `RepasoScoring`, `RepasoSentence`, `RepasoPairLine`, `RepasoWhere`, `RepasoSay`, `RepasoWord`, `RepasoData`, `parseRepasoData`, `repasoStoryFinished`, `repasoTokens`, `RepasoServing`, `RepasoCatalog`, `repasoServing`) to `@coqui/contracts`.
2. Port `word_pictures.dart` (`WORD_PICTURE_INDEX_PATH`, `isValidWordAssetPath`, `WordPictureEntry`, `WordPictureIndex`, `parseWordPictureIndex`, `WordPictureCatalog`, `wordPicturePath`) to `@coqui/contracts`.
3. Wire `ContentCatalog` in `@coqui/content` to expose typed/validated `RepasoCatalog` (`repaso`) and `WordPictureCatalog` (`wordPictureIndex`) instead of raw JSON `Fields | null`.

## Why

Story #1594 (`@coqui/feature-words`) requires the shared Repaso serving rules and dedicated word-picture validation contract so word counts, return dates, game chips, and dedicated `word_assets/<slug>.png` pictures cannot drift between the Words tab and future Repaso review sessions.

## What I am using meanwhile

Local stand-ins in `coqui-next/packages/features/words/src/repaso-serving.ts` and `coqui-next/packages/features/words/src/word-pictures.ts` that duck-type either pre-parsed `RepasoData`/`WordPictureIndex` or raw `ContentCatalog.repaso` / `ContentCatalog.wordPictureIndex` JSON and fail closed on missing or invalid entries.

## Order and branch

- Issue #1594 (`lane/next-feature-words/1594`)
