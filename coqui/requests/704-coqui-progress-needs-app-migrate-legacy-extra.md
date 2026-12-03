## What I need

In `coqui/app/lib/src/app.dart`, call `progress.migrateLegacyExtra(...)` with the loaded course words (e.g. from `RepasoCatalog.repaso?.words` and `course.pairs`) after loading a language's course (and after profile import if applicable).

## Why

Story #704 implements `AddedWordsProgressStore` and `PalabrasStore.migrateLegacyExtra(Iterable<String> courseWords)` in `coqui_progress` so exact course-word entries in legacy `db.extra` migrate to `addedWords` (with `AddedWordSource.migrated`) and become due today in Repaso, while goals and non-matching entries remain in `db.extra`. `coqui_progress` does not know the course vocabulary on its own, so `app` needs to invoke `migrateLegacyExtra` once the course catalog is loaded (and after importing a profile JSON).

## What I am using meanwhile

Nothing in `coqui_progress`. `PalabrasStore` exposes `migrateLegacyExtra(Iterable<String> courseWords)` and an optional `courseWords:` constructor parameter, both tested directly in `coqui_progress`.

## Order and branch

#704, `lane/coqui_progress/704`.
