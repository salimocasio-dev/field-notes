## What I need

`ContentCatalog` in `@coqui/content` should implement `RepasoCatalog` and `WordPictureCatalog` from `@coqui/contracts`. Its `repaso` getter should return `RepasoData | null` built with `parseRepasoData`, and its `wordPictureIndex` getter should return a `WordPictureIndex` built with `parseWordPictureIndex`, instead of the raw JSON it returns now. A file that cannot be read should give `null` for `repaso` and `WordPictureIndex.empty` for the index, as the Dart catalog does.

This carries over item 3 of the earlier request from the words feature (#1594).

## Why

`@coqui/contracts` now publishes the Repaso and word-picture rules (#1705). Once the catalog hands over typed values, every consumer (Words, Review, Library, Speaking, Town) reads the same parsed data, and `supportsRepasoCatalog` and `supportsWordPictureCatalog` become true for the real catalog.

## What I am using meanwhile

`repasoDataOf(course)` and `wordPictureIndexOf(course)` accept either the typed value or the raw JSON `ContentCatalog` returns today. They parse a raw object once and give `null` (or the empty index) when it cannot be read. The two `supports...` guards are false for a catalog that still returns raw JSON, so consumers should call the two `...Of` functions.

## Order and branch

Order #1705, branch `lane/next-contracts/1705`.
