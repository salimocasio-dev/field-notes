# 38. The offline Spanish dictionary for word meanings

Story `#958`, epics `#701` and `#785`. Written Dec 6, 2026. Source corrected Dec 7, 2026 (`#1054`): the raw English Wiktionary extract, as `#1026` pinned it. No code, no download and no spend in this story. The stories in section 8 build it.

Salim's words:

- "i didnt ban transliation, thats a misrepresentation of my position" and, about a tap that shows no meaning, "otherwise there would be no reason to tap it" (Nov 30, `#434`).
- "thats fine. and so are you answers. reposa is ready." (Dec 5, approving: a course word brings the course's meaning; any other word gets its meaning from an offline dictionary, and the learner can change it.)

---

## 1. The short answer

| Question | Answer |
| --- | --- |
| Source | English Wiktionary's Spanish entries, read from the free wiktextract file at kaikki.org. The meanings are short English glosses written by Wiktionary's editors. |
| Licence | CC BY-SA 4.0 (Wiktionary is also GFDL). Allowed in a paid app. We credit it in Yo, About, Licences, and the file itself stays free to copy (section 3). |
| Which words | The 20,000 most-used Spanish headwords (*comer*, *casa*), plus the forms people actually meet (*fue*, *tengo*, *casas*), picked and ordered by the OpenSubtitles frequency list (FrequencyWords). |
| Size | Expected 1.2 to 2 MB as a plain file, about 0.5 to 0.7 MB when compressed. The tool refuses anything over 3 MB. |
| Where it lives | Bundled in the app: `coqui/app/assets/dictionary/es-en.tsv`. Read once from the app's own files. No network call and no language-model call per tap. |
| Not in it | The meaning field stays empty and the learner types it, as today. A Town tap says plainly that the word is not in the dictionary. |
| Money | $0. Both downloads are free and nothing runs on a server. |

The best source is free, so this page does not stop for a price.

## 2. Why this source

| Option | Licence | Fit | Verdict |
| --- | --- | --- | --- |
| **English Wiktionary, Spanish entries (wiktextract)** | CC BY-SA 4.0 and GFDL | English learner-style meanings; every verb form points to its infinitive; senses carry region tags, including Puerto Rico and the Caribbean | **Chosen** |
| FreeDict Spanish-English | GNU GPL | Small, and GPL data inside a closed app is a risk we do not need | No |
| Apertium Spanish-English | GNU GPL | Built for machine translation, not for showing a learner a meaning | No |
| Spanish WordNet (Open Multilingual Wordnet) | CC BY | Links words to English WordNet senses, which read like definitions, not short meanings | No |
| A paid dictionary or API | Paid, per app or per call | Most work over the network per lookup, which the story rules out | Not needed |
| A language model per tap | Paid per call | Ruled out by Salim (`#788`) | No |

Wiktionary also fits Puerto Rican Spanish better than the others: a sense tagged Puerto Rico or Caribbean (*guagua*: bus) can be put first (section 4).

## 3. The licence, checked on Dec 6, 2026

What each source says:

- **Wiktionary** (https://en.wiktionary.org/wiki/Wiktionary:Copyrights): text is "dual-licensed to the public under both the Creative Commons Attribution-ShareAlike 4.0 International License (CC-BY-SA) and the GNU Free Documentation License (GFDL)". We use it under CC BY-SA 4.0.
- **CC BY-SA 4.0** (https://creativecommons.org/licenses/by-sa/4.0/legalcode.en): nothing in it forbids commercial use or charging money. Its conditions are credit (section 3(a)(1)), share-alike for a changed copy (section 3(b)), and no added terms that restrict the people who receive it (section 2(a)(5)(C)).
- **wiktextract and kaikki.org** (https://kaikki.org/dictionary/Spanish/index.html): a machine extraction of Wiktionary by Tatu Ylonen. kaikki.org states no licence of its own, so the text keeps Wiktionary's licence. It asks for a citation and a link, which we give. We read kaikki's **raw** extract of English Wiktionary (`raw-wiktextract-data.jsonl.gz`, every language in one file) and keep its Spanish entries. Not kaikki's "postprocessed" Spanish file: that file is marked deprecated and says it merged "additional data from other sources" whose terms it does not name. Not `downloads/es/es-extract.jsonl.gz` either: it comes from Spanish Wiktionary, so its meanings are in Spanish.
- **FrequencyWords** (https://github.com/hermitdave/FrequencyWords): "MIT License for code. CC-by-sa-4.0 for content." Its lists are counted from OpenSubtitles 2018. We ship no counts, only which words are in the file and their order, and we credit it anyway.

What Coquí must do, all four:

1. **Credit in the app.** Yo, About, Licences shows this paragraph (story 5):
   > Word meanings: Wiktionary (en.wiktionary.org), by its contributors, under CC BY-SA 4.0 (creativecommons.org/licenses/by-sa/4.0). We shortened them. Extracted with wiktextract by Tatu Ylonen (kaikki.org). Which words, and their order: FrequencyWords by Hermit Dave, from OpenSubtitles, CC BY-SA 4.0. The dictionary file is free to copy under the same licence.
2. **A notice in the file.** The file's first lines name the sources, the licence and its link, and say the meanings were shortened (section 5). `coqui/app/assets/dictionary/NOTICE.md` beside it holds the full credits and how the file was made.
3. **The file stays CC BY-SA 4.0.** It ships as plain text, never encrypted or hidden. When the app gets its own terms, they say the dictionary file is under CC BY-SA 4.0 and not under the app's terms.
4. **It stays public.** The file is in this public repo. If the repo is made private, the file and its notice are first published somewhere public (the site), so nobody who receives the app is kept from the file.

This is a careful reading of the licence texts, not a lawyer's opinion. Before the first paid release, the LLC's lawyer should read this section.

## 4. Which words go in

**Inputs**, both free, pinned in `coqui/tool/dictionary_sources.json` (address, date, sha256):

- Wiktionary: kaikki.org's raw extract of English Wiktionary, every language in one file, `https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz` (2.9 GB compressed; extracted Oct 30, 2026 from the Oct 1, 2026 dump). The tool streams it and keeps only the entries with `lang_code` `es` (step 2). If that address or file changes, a `lane:tool` story updates `dictionary_sources.json` first. Never `downloads/es/es-extract.jsonl.gz`: that file is from Spanish Wiktionary, its Spanish entries (*perro* among them) have Spanish meanings, and it fails the English check in step 6. Never the deprecated postprocessed Spanish file either.
- Frequency: `content/2018/es/es_50k.txt` of FrequencyWords, pinned to commit `bd9e23103f0a7f89b4c604ecf8638e6f62ee0211` (dated Feb 14, 2019): `https://raw.githubusercontent.com/hermitdave/FrequencyWords/bd9e23103f0a7f89b4c604ecf8638e6f62ee0211/content/2018/es/es_50k.txt`. Lines are `word count`.

**The steps the tool follows:**

1. **Forms in use.** Read the frequency list: up to 50,000 lower-case word forms with their counts.
2. **Entries.** Read the extract one line at a time. Keep entries with `lang_code` `es`. Skip proper names, symbols, characters, letters, prefixes and suffixes (`pos` `name`, `symbol`, `character`, `letter`, `prefix`, `suffix`), and any headword with a space or a `|` in it (phrases wait for a later version).
3. **A headword's meaning.** Take the entry's senses in Wiktionary's order, across all its parts of speech:
   - Drop a sense tagged `obsolete`, `archaic`, `dated`, `rare`, `vulgar`, `offensive`, `derogatory` or `slur`. A sense's tags are its own plus its entry's, read from both `tags` and `raw_tags`.
   - Drop a sense that only says it is a form of another word (`form_of` or `alt_of`): those become form rows (step 4).
   - The text is the sense's last gloss (`glosses[-1]`), with tabs and line breaks turned into spaces.
   - Region order, in three groups, keeping Wiktionary's order inside each group: first, senses with any of the tags `Puerto-Rico`, `Caribbean`, `Cuba`, `Dominican-Republic` or `Latin-America` (the near group); then senses with no region tag; then senses whose region tags are all other regions. *guagua* lists "a trivial thing" (no region tag) before "bus" (`Canary-Islands`, `Caribbean`), and this order puts "bus" first. The region tags are a list at the top of the tool: the five near ones, plus `Spain`, `Canary-Islands`, `Mexico`, `Central-America`, `Colombia`, `Venezuela`, `Ecuador`, `Peru`, `Bolivia`, `Chile`, `Andes`, `Argentina`, `Uruguay`, `Paraguay`, `Rioplatense`, `US`, `Philippines` and `Equatorial-Guinea`. Tags compare without case, and a space counts as a hyphen.
   - Keep up to 3 senses, joined by `; `, 80 characters at most. Drop senses from the end until it fits. If the first sense alone is longer, cut it at the last space before 79 characters and add `…`.
   - A headword with no sense left is not in the file.
4. **Forms.** For each form in the frequency list that Wiktionary lists as a form of a headword (`form_of` or `alt_of`), keep up to 2 headwords, the more used first. *fue* gives *ir* and *ser*; *tengo* gives *tener*.
5. **Rank and cut.** A headword's use is its own count plus the counts of all its forms in the list. Keep the 20,000 most-used headwords that have a meaning. Keep the forms that point to a kept headword.
6. **Checks.** The tool fails unless: *perro*'s meaning contains "dog" (this also proves the glosses are English); *tengo* points to *tener*; *fue* points to *ir* and *ser*; if *guagua* is in the file, its meaning starts with a sense containing "bus"; the file has at most 20,000 headwords; and the file is at most 3 MB.
7. It prints the number of headwords, the number of forms and the size in bytes, and writes them into the file's header (section 5). The header's dump date is the `wiktionary` `date` in `dictionary_sources.json`.

**Expected:** about 20,000 headwords and 25,000 to 35,000 forms, 1.2 to 2 MB. Story 6 reports the real numbers.

## 5. The file

**Where:** `coqui/app/assets/dictionary/es-en.tsv`, with `coqui/app/assets/dictionary/NOTICE.md`, listed under `assets:` in `coqui/app/pubspec.yaml` as `assets/dictionary/`.

It lives in the app because the app is where Flutter bundles files into the phone build. Course files are fetched from the site by address today, so a dictionary kept with them would not be offline. `coqui_content` is pure Dart and cannot bundle a file. On the web the file is fetched once with the app's other files and kept by the browser.

**Format:** UTF-8 text, one row per line, `\n` line ends, fields split by one tab.

```
# coqui-dictionary 1
# Spanish to English word meanings. CC BY-SA 4.0: https://creativecommons.org/licenses/by-sa/4.0/
# Meanings from English Wiktionary (https://en.wiktionary.org), by its contributors, shortened by Coquí.
# Extracted with wiktextract (https://kaikki.org), dump 2026-10-01. Word order: FrequencyWords (OpenSubtitles 2018), CC BY-SA 4.0.
# headwords 20000 forms 31234
# bytes 1612345
L	casa	house; home
L	comer	to eat
F	fue	ir|ser
F	casas	casa
```

- A line starting with `#` is a comment. The header above comes first.
- The header's last two lines are the counts: `# headwords <n> forms <n>`, then `# bytes <n>`, the whole file's size in bytes, that line included.
- `L` rows: headword, meaning. All `L` rows come first, most used first.
- `F` rows: form, then its headwords split by `|` (one or two), most used form first. Every headword named in an `F` row has an `L` row.
- Headwords and forms are lower case, with their accents and `ñ`.
- A form spelled the same as a headword has its `L` row. It gets an `F` row only for its other headwords (*como*: `L` for the word "como" itself, and `F como comer`).
- A line with any other first field is skipped, so a later version can add row kinds.

**The tool:** `coqui/tool/make_dictionary.py`, Python 3 with the standard library only, like `make_repaso.py`. It downloads nothing and checks no sum: the builder downloads the two inputs, checks that their sha256 equal the `wiktionary` and `frequency` `sha256` in `coqui/tool/dictionary_sources.json` (stop if either differs), and passes their paths:

```
curl -L -o "$TMPDIR/raw-wiktextract-data.jsonl.gz" https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz
curl -L -o "$TMPDIR/es_50k.txt" https://raw.githubusercontent.com/hermitdave/FrequencyWords/bd9e23103f0a7f89b4c604ecf8638e6f62ee0211/content/2018/es/es_50k.txt
shasum -a 256 "$TMPDIR/raw-wiktextract-data.jsonl.gz" "$TMPDIR/es_50k.txt"
python3 coqui/tool/make_dictionary.py --wiktionary "$TMPDIR/raw-wiktextract-data.jsonl.gz" --frequency "$TMPDIR/es_50k.txt" --out coqui/app/assets/dictionary/es-en.tsv
```

It reads the `.gz` directly, one line at a time, so the 2.9 GB file is never unpacked to disk. The same inputs always give the same file, byte for byte. Its tests (`coqui/tool/test/test_make_dictionary.py`, on small fixtures in `coqui/tool/test/fixtures/dictionary/`) run in `coqui/tool/test_all.sh` next to `test_make_repaso.py`. They need no download.

## 6. The lookup

**The contract** (`coqui_contracts`):

```dart
/// One meaning the offline dictionary gives for a word.
class DictionaryMeaning {
  const DictionaryMeaning({required this.headword, required this.meaning});

  /// The word the meaning belongs to: the word itself, or its headword
  /// when the word is a form (`fue` gives `ir` and `ser`).
  final String headword;

  /// Short English meaning, at most 80 characters.
  final String meaning;
}

/// Word meanings kept on the device. Never uses a network, never calls a
/// language model, never throws, and no returned future fails.
abstract interface class WordDictionary {
  /// The `Language.code` of the words it holds (`es`).
  String get languageCode;

  /// Up to two meanings for [word] as typed or tapped, more used first.
  /// Empty when the dictionary does not have it.
  Future<List<DictionaryMeaning>> lookup(String word);
}
```

**The rules** (`OfflineDictionary` in `coqui_content`, which implements `WordDictionary`):

1. **Clean the word:** trim it, take off anything at either end that is not a letter (`¿ ¡ . , ; : ! ? " ' « » … ( )`), then lower-case it. An empty word gives nothing.
2. **Exact match:** the `L` row of the word comes first. Then the `L` rows of the headwords its `F` row names. No headword twice, two at most.
3. **Without accents:** when nothing matched, compare with accents taken off, using `Language.spanish.normalize`, trimmed. *cancion* finds *canción*. When two words give the same key, the first in the file (the more used) wins. *si* finds "si" exactly, so it never reaches *sí*.
4. **Nothing:** an empty list.
5. **A broken or missing file** gives an empty list for every word. It never throws.

**Loading:** `OfflineDictionary.parse(String text)` reads the file. `OfflineDictionary.load(Future<String> Function() read)` reads it once, on the first lookup or when the app warms it, and keeps it in memory. Every lookup waits for that one read.

**Wiring:** `Services.dictionary` (`WordDictionary?`, in `coqui_wiring`) is null when the shell gives none, as in tests and on the fakes. The app reads `assets/dictionary/es-en.tsv` with `rootBundle`, starts loading it in the background after the first frame, and passes it to `Services`.

**How a screen uses it:**

- A course or Town pack meaning always wins. The dictionary is only for words the course does not know.
- A screen asks the dictionary only when `services.dictionary?.languageCode == course.language.code`. French and Arabic have no dictionary yet, so they take the "not in it" path.
- **Words, "Add a word" (`#959`):** the meaning field is filled from the results, in their order, joined by ` / `. A result whose headword is the typed word shows its meaning alone; a result with another headword shows `headword: meaning`. *casa* gives `house; home`; *fue* gives `ir: to go / ser: to be`; *como* gives `like; as / comer: to eat`. The learner can change it.
- **Town, tapping a word:** the chip shows `ir — to go · ser — to be`, the same `headword — meaning` shape as a pack word today. A dictionary word has no recording, so it is said with the phone's voice when `Services.phoneVoice` can speak the course's locale, as added words are, and is silent otherwise.

## 7. When the word is not in it

- **Words, "Add a word":** the field stays empty with "Type what it means", and "Add to Repaso" stays off until there is a meaning, as today (`#959`).
- **Town tap:** the chip shows the word with "Not in the dictionary yet." A tap never shows nothing.
- Never a network call, a language model, or a guess from another language.

## 8. The stories that follow, in order

One lane each. Each is `status:blocked` until the ones it waits for are merged.

| # | Story | Lane | Waits for |
| --- | --- | --- | --- |
| 1 | `#1025`: the `WordDictionary` contract and `DictionaryMeaning` | `lane:coqui_contracts` (locked: Claude Code signs off, no auto-merge) | this page |
| 2 | `#1026`: `make_dictionary.py`, its fixtures, its tests and `dictionary_sources.json` | `lane:tool` | this page |
| 3 | `#1027`: `OfflineDictionary`, the lookup and loading rules of section 6, tested on the VM and Chrome | `lane:coqui_content` | 1 |
| 4 | `#1028`: `Services.dictionary` | `lane:coqui_wiring` | 1 |
| 5 | `#1029`: the credit paragraph in Yo, About, Licences | `lane:feature_profile` | this page |
| 6 | `#1030`: the file. Run the tool, commit `es-en.tsv` and `NOTICE.md`, load it in the background, pass it to `Services`, and report the real counts and size | `lane:app` | 2, 3, 4, 5 |
| 7 | `#959`: "Add a word" fills the meaning from the dictionary | `lane:feature_words` | 1, 4 (live with 6) |
| 8 | `#1031`: tapping a Town word falls back to the dictionary | `lane:feature_town` | 1, 4 (live with 6) |

Stories 7 and 8 test against a small fake `WordDictionary` written in their own tests. The credit (5) must be merged before the file (6) goes live.

Later, not filed yet: the same fallback for word taps in the Biblioteca reader and in video transcripts, and dictionaries for French and Arabic.
