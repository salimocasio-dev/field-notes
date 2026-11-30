# 378 content needs coqui_content: the word picture index

## What I need

`coqui_content` reads `libros/word_assets/index.json` (written by `content/word_assets/draw.js`, format `{"v": 1, "palabras": [{"w", "lugar", "picturable", "img", "espera"?}]}`, one entry per word of `historia/datos/repaso.json`, in the same order) and hands each word's `picturable` / `img` / `espera` to Repaso through the word-picture metadata asked for in `coqui/requests/10-feature-review-needs-coqui-contracts-word-picture-metadata.md`, so `feature_review`'s `wordAssets` map is filled from real data instead of `const {}`.

- A word with `img: null` gets no picture.
- `espera: "pose"` words wait for the kid's poses (#388). They must not be treated as `picturable: false`.
- The pictures are served at `libros/word_assets/<slug>.png`, which `defaultBookImageUrl` already resolves, and `img` already carries the `word_assets/` prefix that `isDedicatedWordAssetPath` requires.
- The ¿Cuál? wrong picture is chosen by `feature_review` from the other drawn words.

## Why

Story #378 (a picture for every concrete Repaso word) and request 10.

## What I am using meanwhile

Nothing reads the index yet. Repaso keeps its `wordAssets: const {}` fallback.

## Order and branch

#378, `lane/content/378`.
