# What I need

Correct page 38, sections 4 and 5, and the download command for #1030 to use the raw English Wiktionary extract at `https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz` (2.9 GB compressed, dump dated 2026-10-01). The generator streams it and filters for Spanish entries by `lang_code: es`. Check the compressed input against the SHA-256 in `coqui/tool/dictionary_sources.json`.

# Why

Kaikki lists `downloads/es/es-extract.jsonl.gz` under other Wiktionary editions. Its `lang_code: es` records have Spanish glosses, including the entry for *perro*, so the file fails the English-gloss check in step 6. Kaikki’s smaller Spanish-language subset of the English edition is postprocessed and deprecated.

# What I am using meanwhile

The generator’s source manifest pins the raw English edition. The generator and its tests read local inputs supplied by path.

# Order and branch

#1026, `lane/tool/1026`.
