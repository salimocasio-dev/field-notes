# 40. One name per word, and one backup file

Dec 8, 2026. Story #1205, epics #786 and #787. Checked on `main` `6ed72aa4`.

Salim's words:

- "the whole point is that someone can use this app for all their language hours." (Dec 3, 2026)
- "Each language skill keeps its own retention value per word." (Dec 3, 2026)
- Dec 8, 2026, about the Dec 3 list: "Clean up all five".

This page settles two gaps left in #786. For each one it gives the rule, which package owns it, what happens to progress already saved on a phone, and the tests that prove it. The build stories are at the end. No code changes with this page.

---

## Part 1. One name per word

### What is wrong today

The progress store keeps each word under a plain string, exactly as written. It never changes case or spelling (`coqui_progress/lib/src/palabras_word_records.dart:50-70`).

The Town has two names for every word: the item id (`item_bed`) and the word itself (`cama`). It writes one or the other depending on the path:

- The world engine writes the item id for a word it has never seen. It only uses the word itself when a record under the word already exists (`coqui_world/lib/src/town_interactions.dart:170-184`).
- The rooms always write the item id: prop taps (`feature_town/lib/src/room/room_prop_taps.dart:156`), Mamá's lines (`room_voice_lines.dart:36-40`, ids from content `provesWords`), the teacher's intro answers (`room_teacher_answers.dart:47`, `:96`, `:102`).
- Rechecks pick the id first, then the word (`coqui_world/lib/src/town_a1.dart:593-598`, `feature_town/lib/src/town_a1_layer.dart:1179-1188`).
- Readers check both names everywhere (`town_unlocks.dart:60-61` `itemWordKeys` and the places that call it). `isItemEligibleForSpeaking` reads only one of the two (`town_unlocks.dart:120`).

Everything else names a word by the word itself. That includes Classic stories, Repaso, the reader, videos, calls and added words. 152 of the 167 Repaso words are also Town words.

What the learner sees:

- Palabras lists every record, so `cama` and `item_bed` are two rows, and `item_bed` has no meaning (`feature_words/lib/src/words_view.dart:606`, `words_tab.dart:796`).
- The word count in Yo and Hablar's speaking count count both (`feature_profile/lib/src/languages_data.dart:197`, `feature_speaking/lib/src/hablar_model.dart:641-644`).
- Repaso never shows an `item_*` key, because it cannot serve one. So whatever the Town taught under the id never reaches Repaso's schedule.
- In French and Arabic every Town word shows in Palabras as a bare `item_*` row.

### The rule

**A word's saved name is the word itself, never an item id.**

- The saved name is the item's `lemma`, trimmed, inner spaces collapsed to one, and lowercased. Accents stay: `papa` and `papá` are two words. This is the rule added words already use (`addedWordKey`, `coqui_contracts/lib/src/added_words.dart:49`). Both rules become one function, so they cannot drift apart.
- Item ids stay what they are: how content and code name an item (rooms, `provesWords`, cards). An id is turned into the saved name at the moment of writing. An id that is not in the pack is never written.
- **Same spelling, one record.** The es pack has two pairs: `banco` (`item_bank`, `item_park_bench`) and `fuerte` (`adj_strong`, `item_fort`). Each pair shares one record. The learner hears and says the same sound for both, and the meaning sheet already shows every meaning of a spelling. Where code needs one item for a due word, it takes the item in the current room, else the lowest id.
- Each skill keeps its own record. Nothing here mixes ear, mouth and read.

### Who owns it

| Package | What it owns |
| --- | --- |
| `coqui_contracts` (locked) | `wordProgressKey(word)`, `TownItem.progressKey`, `TownPack.itemsForProgressKey(key)`, and the optional interface `WordKeyMergeStore` with the merge rules below. One definition, used by everyone. |
| `coqui_progress` | `PalabrasStore.mergeWordKey(from, into)`. |
| `coqui_world` | Every engine write and read uses `progressKey`; the double checks go. |
| `feature_town` | Every room write and read uses `progressKey`. |
| `app` | Merges old records when the Town starts (below). |

`feature_town` cannot depend on `coqui_world`, so the rule has to live in contracts.

### Progress already saved on a phone

Phones already hold `item_*` records, sometimes next to a record for the same word. The app fixes them on every Town start:

- For each item in the language's pack that has a record under its id, the app calls `mergeWordKey(item.id, item.progressKey)`.
- It runs before the first Town frame, in es, fr and ar.
- It needs no "done" flag. Once no id records are left it does nothing, and it also fixes a backup file made before the fix.

Merging two records (one id record, one word record, or two ids into one word):

- **Each skill on its own** (ear, mouth, read). Take the whole skill record from whichever side has the higher `etapa` (stage), then the higher `bien`, then the later `ultima`. Never add numbers together: the schedule fields only make sense as a set.
- `primera` (first seen) is the earlier of the two non-zero values. `oida` (times heard) is the sum.
- `met` is set if either side has it.
- The recheck flag stays only if every side that is met still needs it. A recheck one side already passed is not asked again.
- The result is saved under the word, with `w` set to the word. The id record is deleted, in one save.

Example. `item_bed` has ear at stage 3 from the Town. `cama` has ear at stage 1 and mouth at stage 2 from a Classic story. The result is one `cama` with ear at stage 3 and mouth at stage 2.

What changes for the learner:

- Palabras shows each word once, by the word.
- Yo's word count drops to the real number.
- The 152 shared words now feed one Repaso schedule.

### Tests that prove it

- contracts: the key rule (spaces, case, accents, `¿cómo estás?`); `itemsForProgressKey('banco')` gives both items, sorted.
- coqui_progress: each merge case above, including two ids into one word and the flags; the result survives a reload.
- coqui_world: intro, ear, mouth, wrong-item and plan writes all land on `cama`. After a full test day, no saved key equals any item id in the pack. A Classic `cama` and a Town grade of `item_bed` give one record.
- feature_town: a prop tap, a Mamá line proving `item_house` and a teacher answer each save the word, never an id.
- app: a saved file with `item_bed` and `cama` opens with one `cama` row in Palabras. `item_bank` and `item_park_bench` give one `banco`. French rows show words. A second start changes nothing. `papa` and `papá` stay two rows.

### Not in this part

Town words that are not Repaso words (about 770 in es) still cannot be served by Repaso: it has no clips or pictures for them. After this part they show in Palabras by their word; Repaso serving them is a separate story.

---

## Part 2. One backup file

### What is wrong today

`PalabrasStore.export()` is one language's word file (`coqui.<lang>.palabras.v1`) and nothing else. It also has no format marker and no language code. Nothing in the app calls it, and Yo has no screen for it.

It leaves out:

| Saved under | What |
| --- | --- |
| `coqui.shared.v1` | streak days, minutes, the chosen language |
| `coqui.<other lang>.palabras.v1` | every other language |
| `coqui.town_<lang>.town_save` | the Town (`TownSave`, `schemaVersion` 1) |
| `coqui.biblioteca.texts`, `.place:<id>`, `.body:<id>`, `.chapters:<id>` | books and reading places |
| book files (`coqui_books/` on phones, IndexedDB `coqui_books` on the web) | book bodies |
| `coqui.video.saved`, `.watch_progress`, `.playlist_places`, `.transcript.<id>` | videos |
| `coqui.juego.*`, `coqui.feature_check.*`, `coqui.review.*`, `coqui.leer.settings`, `coqui.yo.*` | story memory, exams in progress, feature settings |

`import()` writes into one language and leaves the streak alone. It also accepts `{"palabras": null}`, which breaks that language even after a restart (`coqui_progress/lib/src/js.dart:94-108`).

`reset()` clears one language. The streak, Town, books and videos stay, and the old `coqui.palabras.v1` copies Spanish back on the next start (`shared_progress.dart:345-358`).

### The rule

**One file holds everything the learner made on this device. Opening a backup replaces everything, or nothing.**

The file is JSON:

```json
{
  "format": "coqui-progress",
  "version": 1,
  "made": "2026-12-08T14:03:00-04:00",
  "build": "412",
  "keys": {
    "coqui.shared.v1": "<the saved text, as is>",
    "coqui.es.palabras.v1": "...",
    "coqui.town_es.town_save": "...",
    "coqui.biblioteca.texts": "..."
  },
  "books": {
    "biblioteca-1765200000000-0": "<the book body, as is>"
  }
}
```

- **`keys`** holds every saved key that starts with `coqui.`, with its text exactly as saved. There are two exceptions:
  - `coqui.palabras.v1`: the old copy, which must never come back.
  - `coqui.hablaprueba.run`: voice-test diagnostics.

  Copying every key means a feature that adds a key later is in the backup with no extra work.
- **`books`** holds every book body by id.
- Sound clip caches are not included; they download again.
- **Making the file.** First, every store and the Town save queue are written out. The file is named `coqui-progress-<date>.json`.
- **Opening a file.** Nothing is written until the whole file has been checked:
  - it says `coqui-progress`;
  - its version is not newer than this app's;
  - each language file passes `PalabrasStore.checkFile`;
  - the shared file passes `SharedProgress.checkFile`;
  - each Town save reads with `TownSave.fromJson`.

  The learner then sees a summary and confirms.
- **Replacing.**
  1. Keep the current keys and books in memory.
  2. Delete them, including the old `coqui.palabras.v1`.
  3. Write the file's keys, reading each one back, then its books.
  4. If any write fails, delete every key and book already written from the file, then write the kept copy back and say nothing changed. A key or book the device did not have before must not survive a failed restore.
  5. The app rebuilds every store from storage, as at a cold start, and opens the Town.
- **Start over** deletes every `coqui.` key (the old copy too) and every book. The app then rebuilds and opens the welcome. All languages go: it is "start over", not "forget Spanish".
- **Versions.** `version` 1 is this format. A later app reads older versions and converts them. An older app refuses a newer file. Version 1 needs no migration, because it copies saved text as is. A file made before the Part 1 fix is cleaned by the next Town start.

### Who owns it

| Package | What it owns |
| --- | --- |
| `coqui_contracts` (locked) | The seams, all optional interfaces:<ul><li>`ListableKeyValueStore.keys()`</li><li>`ListableBookFileStore.bookIds()`</li><li>`BackupFileSaver.save(name, text)`</li><li>`ProgressBackup` (`makeFile`, `inspect`, `restore`, `eraseAll`)</li><li>`BackupSummary` and `BackupFileException` (`notBackup`, `newerVersion`, `damaged`, `writeFailed`)</li><li>the format name, version, key prefix and excluded keys</li></ul> |
| `coqui_progress` | `import` refuses null and wrong-typed fields; `PalabrasStore.checkFile` and `SharedProgress.checkFile`. |
| `coqui_platform` | Key listing on the web and phone stores. Book id listing. Saving the file: a download on the web; on Android, a folder the learner picks; on iOS, the app's Documents folder, which shows in Files. |
| `coqui_wiring` | Optional `Services.progressBackup` and `Services.backupFileSaver`. |
| `coqui_testing` | `FakeProgressBackup`, `FakeBackupFileSaver`. |
| `app` | `AppProgressBackup`: the file, the checks, replace-or-nothing, start over, rebuilding after both, and iOS Files sharing. The app is the only package that sees every store. |
| `feature_profile` | The two rows in Yo and their screens. |

### What the learner sees (Yo)

**Move my progress**

- **Save a backup file**: saves the file, then says "Saved to <place>."
- **Open a backup file**: the learner picks a file and sees: "From Dec 8, 2026. Spanish: 312 words. French: 20 words. 14-day streak. 9 h 40 min. 3 books. 5 videos." Then "Replace my progress with this file?", with **Replace** and **Cancel**.
- If the file is refused, nothing changes and the learner sees why:
  - not a backup: "This is not a Coquí backup file."
  - newer: "This file is from a newer Coquí. Update the app first."
  - damaged: "This file is damaged. Nothing was changed."
  - failed write: "Coquí could not save it. Nothing was changed."

**Start over**

- Lists what goes: every language's words, the streak and minutes, the Town, books, videos and settings.
- Offers **Save a backup file first**.
- Erases only after a second, separate "Erase everything".

Both rows are hidden when the app gives Yo no `progressBackup`.

### Progress already saved on a phone

Nothing moves. The backup reads what is there. The first backup made after the update holds everything already on the phone, including old `item_*` records, which Part 1 cleans up at the next Town start.

### Tests that prove it

- coqui_progress: `{"palabras": null}`, `{"palabras": []}`, a word record that is a string, and `{"dias": null}` in the shared file are each refused, with the store unchanged. A real file passes `checkFile` and round-trips.
- coqui_platform: keys are listed after writes and deletes, with only `coqui.` keys. Book ids are listed after a write and a delete. A cancelled save returns null.
- app: the round trip.
  1. Save words in es and fr, a streak and minutes, a Town save, a book with a reading place, and a saved video.
  2. Make the file, start over, and open the file.
  3. Every key and every book comes back equal.

  And:
  - `null`, `{}`, a newer version and a damaged language file are refused, with nothing changed.
  - A write that fails halfway, after the file added a key and a book this device did not have, leaves exactly the old progress: the added ones are gone too.
  - After start over and a restart, no Spanish comes back.
- feature_profile (on the fakes): each button, cancel, each refusal message, the double confirm, and the rows hidden without the seam.

---

## The build stories

All are `status:blocked` until this page merges. Then the ones with nothing left to wait on become ready. Each holds one lane.

**One name per word (#786)**

| Order | Story | Lane | Waits on |
| --- | --- | --- | --- |
| 1 | #1233 one saved name per word | `coqui_contracts` (locked) | this page |
| 2 | #1234 merge an old item-id record | `coqui_progress` | #1233 |
| 2 | #1235 the Town saves the word, never its id | `coqui_world` | #1233 |
| 2 | #1236 rooms save the word, never its id | `feature_town` | #1233 |
| 3 | #1237 merge saved item-id words at Town start | `app` | #1234, #1235, #1236 |

**One backup file (#786, with the Yo screens for #787)**

| Order | Story | Lane | Waits on |
| --- | --- | --- | --- |
| 1 | #1238 backup seams | `coqui_contracts` (locked) | this page |
| 1 | #1239 import never saves a null field; `checkFile` | `coqui_progress` | this page |
| 2 | #1240 list keys and books; save the file | `coqui_platform` | #1238 |
| 2 | #1241 `Services.progressBackup` | `coqui_wiring` | #1238 |
| 2 | #1242 the backup fakes | `coqui_testing` | #1238 |
| 3 | #1243 one backup file; replace or nothing; start over | `app` | #1239, #1240, #1241 |
| 4 | #1244 Move my progress and Start over in Yo (#787) | `feature_profile` | #1241, #1242 |

#1244 can be built on the fakes before #1243. A build that shows the Yo rows needs #1243, otherwise the rows stay hidden.

The two contracts stories touch the locked package. They do not merge on their own: they keep the Claude sign-off rule and cross-company review.
