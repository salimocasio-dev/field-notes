## What I need

Use `ProgressStoreCollection.hasProgress` for saved-language status in the profile when the collection is available. Make the fallback in `languages_data.dart` account for valid saved checks where supported, including resumable checkpoints and failed completed exams.

## Why

The shared store now lists check-only languages as having progress. The profile's word and story activity check can still classify those entries as languages without progress.

## What I am using meanwhile

The progress package uses the same visibility predicate for loaded and persisted records. It verifies that clearing the last checkpoint removes the language from the saved progress list.

## Order and branch

#794, `lane/coqui_progress/794`.
