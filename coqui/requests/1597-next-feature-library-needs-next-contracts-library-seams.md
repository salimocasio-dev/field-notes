# Next contracts: library seams for VideoShelf, RepasoCatalog, and platform import adapters

## What I need
- From `@coqui/contracts`:
  1. Video shelf contracts matching `coqui_contracts/lib/src/video_shelf.dart`: `VideoShelfKind` (`"video" | "playlist"`), `VideoShelfCard`, `VideoShelfData`, and `VideoShelfSource` (`shelf`, `changes`), plus a `@coqui/wiring` hook `useVideoShelf()`.
  2. Repaso catalog/serving contracts matching `coqui_contracts/lib/src/repaso.dart`: `RepasoWord`, `RepasoSentence`, `RepasoData`, `RepasoCatalog`, `RepasoServing`, and `repasoServing(course, progress)` so course-word audio, meanings, and due-today review state flow cleanly without local structural shims.
  3. Import source contracts matching `coqui_contracts/lib/src/import_sources.dart` & `book_import.dart`: `PickedImportFile`, `ImportFilePicker`, `ScannedPageReader`, `WebPageBlockedError` / `isWebPageBlockedError`, `SharedImport`, and `ShareInbox`, plus scoped `storageSpace(name)` (or first-class `biblioteca`/`leer` storage hooks) in `@coqui/wiring`.

## Why
- `ReadingHome` needs the Video shelf data source (`VideoShelfSource`) to display saved/suggested videos and playlists alongside personal stories and books.
- `ReadingAudio`, `ReaderWordMeanings`, and `ReaderWordKeeper` inspect course vocabulary, solo word clips, meanings, and due-today Repaso status for tapped reader words.
- `ImportScreen` and `BookImporter` delegate native file picking, scanned-PDF OCR, CORS/cross-origin web fetch blocking, and OS Share Inbox handoffs cleanly across web and Capacitor targets.

## What I am using meanwhile
- Local structural interfaces and pure-TypeScript helpers in `coqui-next/packages/features/library/src/contracts.ts`, optional overrides via `LibraryServicesProvider` / `LibraryExtraServices`, and prefixed `KeyValueStore` adapters (`coqui.biblioteca.` and `coqui.leer.`) over `useKeyValueStore()` in `coqui-next/packages/features/library/src/services.ts`.

## Order and branch
- File on `lane/next-feature-library/1597`.
- Land these shared seams on `lane/next-contracts/*` / `lane/next-wiring/*` when ready; `@coqui/feature-library` will adopt them cleanly in a follow-up ticket without breaking callers.
