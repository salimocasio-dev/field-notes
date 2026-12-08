# The offline Spanish dictionary: licence and credits

`es-en.tsv` is Spanish to English word meanings for Coquí. Its format is in `docs/proyecto/38-offline-dictionary.md`, section 5. It is under CC BY-SA 4.0 (https://creativecommons.org/licenses/by-sa/4.0/). It is free to copy under that licence. It is not under the app's own terms. It ships as plain text.

Word meanings: Wiktionary (en.wiktionary.org), by its contributors, under CC BY-SA 4.0 (creativecommons.org/licenses/by-sa/4.0). We shortened them. Extracted with wiktextract by Tatu Ylonen (kaikki.org). Which words, and their order: FrequencyWords by Hermit Dave, from OpenSubtitles, CC BY-SA 4.0. The dictionary file is free to copy under the same licence.

## Sources

- English Wiktionary. Its text is dual-licensed CC BY-SA 4.0 and GFDL; we use it under CC BY-SA 4.0 (https://en.wiktionary.org/wiki/Wiktionary:Copyrights).
  - Read from the kaikki.org raw extract: https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz
  - Wiktionary dump 2026-10-01, extracted 2026-10-30.
  - sha256 `5ff2c072f8099f2d2ce484bd6957bf179f046d2ad37bc36555edf8bb84cb5291`
  - Extractor: Tatu Ylonen, "Wiktextract: Wiktionary as Machine-Readable Structured Data", Proceedings of LREC 2022.
- FrequencyWords by Hermit Dave (https://github.com/hermitdave/FrequencyWords): `content/2018/es/es_50k.txt` at commit `bd9e23103f0a7f89b4c604ecf8638e6f62ee0211`.
  - sha256 `dcff3ad4316192f4dc4ff7d26e637c6ff314ef1ca0f3f720c5649018a71056c0`
  - Its code is MIT and its content is CC BY-SA 4.0. The counts are from OpenSubtitles 2018. No counts are shipped, only which words and their order.

## What we changed

- Kept only Spanish entries.
- Dropped obsolete, archaic, dated, rare, vulgar, offensive, derogatory and slur senses, names, symbols, letters, affixes and phrases.
- Up to 3 senses per word, the last gloss of each, Puerto Rico and Caribbean senses first, at most 80 characters each.
- The meanings and form links of the most used words were checked by hand and, where Wiktionary's first sense misled a learner, chosen or reworded by Coquí (`coqui/tool/dictionary_audit.py`).
- Forms point to up to 2 headwords.
- Only the 20,000 most-used headwords.

## How it was made

Built on 2026-12-08 with Python 3.9.6, from the repo root:

```
curl -L -o "$TMPDIR/raw-wiktextract-data.jsonl.gz" https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz
curl -L -o "$TMPDIR/es_50k.txt" https://raw.githubusercontent.com/hermitdave/FrequencyWords/bd9e23103f0a7f89b4c604ecf8638e6f62ee0211/content/2018/es/es_50k.txt
shasum -a 256 "$TMPDIR/raw-wiktextract-data.jsonl.gz" "$TMPDIR/es_50k.txt"
python3 coqui/tool/make_dictionary.py --wiktionary "$TMPDIR/raw-wiktextract-data.jsonl.gz" --frequency "$TMPDIR/es_50k.txt" --out coqui/app/assets/dictionary/es-en.tsv
```

Result: 20,000 headwords, 27,087 forms, 1,357,919 bytes (527,510 bytes gzipped). The same inputs give the same file, byte for byte.
