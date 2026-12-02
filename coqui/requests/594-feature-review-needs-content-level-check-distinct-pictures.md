## What I need

Updated distinct pictures in `historia/datos/nivel.json` (and dedicated individual word pictures under `#377` for the 26 words without `word_assets/<slug>.png` yet) so no level-check question pairs a word's `si` and `no` minimal pair or identical-crop same-scene distractors.

Audit of all 52 stock questions in `historia/datos/nivel.json` (only 3 pass untouched: `abuela`, `puerta`, `mamá`; 49 fail):

- **18 severe (<10% pixel diff):** `mucho` (2.1%), `café` (2.9%), `tú` (3.5%), `guineo` (3.7%), `rojo` (3.7%), `tengo hambre` (3.8%), `come` (3.8%), `dos` (4.9%), `negro` (5.6%), `leche` (5.7%), `flor` (5.7%), `quiero` (6.9%), `pato` (8.3%), `plato` (8.8%), `cuchara` (8.8%), `arroz` (9.1%), `rápido` (9.5%), `juega` (9.9%).
- **10 moderate (10–20% pixel diff):** `un poco` (11.3%), `caliente` (11.7%), `triste` (11.9%), `perro` (12.1%), `viejo` (12.5%), `corre` (14.3%), `amigo` (17.2%), `hermana` (18.3%), `taza` (19.0%), `olla` (19.1%).
- **21 remaining with same-word `si`/`no` or overlapping same-scene camera crops (overlap >= 0.85):** `ven` (20.4%), `queso` (20.7%), `señora` (21.5%), `jugo` (22.8%), `azúcar` (24.0%), `niña` (26.9%), `abuelo` (27.5%), `pollo` (29.2%), `vuela` (33.5%), `abre` (35.0%), `mi` (36.5%), `lleno` (36.9%), `coge` (40.6%), `vamos` (43.8%), `tira` (44.4%), `se sienta` (66.8%), `silla` (84.2%), `hasta mañana` (87.9%), `familia` (90.8%), `hola` (91.6%), `arriba` (92.0%).

26 of the 52 level words still need new individual art (`word_assets/<slug>.png`) under `#377`: `abre`, `hola`, `se sienta`, `quiero`, `hermana`, `tú`, `juega`, `amigo`, `ven`, `vamos`, `hasta mañana`, `corre`, `rápido`, `tira`, `coge`, `arriba`, `mi`, `vuela`, `come`, `viejo`, `triste`, `tengo hambre`, `caliente`, `lleno`, `mucho`, `un poco`.

## Why

Story #594 ("No two pictures in one question can only be told apart by a small detail; questions that fail this are listed in the PR (new pictures go to #377)").

## What I am using meanwhile

`LevelCheckSession` (`distinctPictures: true` default) deterministically replaces same-word (`si`/`no`) and overlapping same-scene (`cameraOverlap >= 0.85`) distractors with `PictureRef.ofLevel` panels from distinct scenes in `course.levelItems` (raising the worst-case pairwise pixel diff across all 52 questions from 2.1% to 34.6%).

## Order and branch

`#594`, `lane/feature_review/594`.
