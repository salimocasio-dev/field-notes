# feature_video needs coqui_contracts / coqui_progress: a stored CEFR level for the learner

## What I need

A CEFR level for the learner that progress actually records, readable through `ProgressStore`. Either:

- the level check (`PAL.presume` / `db.nivel`) also writes a `cefr` string (`'A1'` to `'C2'`) into `levelResult`, from a mapping the course owns (which story counts reach which level), or
- a new optional interface beside `ProgressStore` (same pattern as `CallProgressStore`), for example `String? get cefrLevel`, that coqui_progress fills in.

Whoever owns the course decides the mapping. feature_video must not invent one.

## Why

Order 577 (lane:feature_video): "The learner's level comes from what progress actually records ... If no honest mapping to a CEFR level exists, don't assume A1: rank suggestions by % known alone, write a request". Today `levelResult` is `{t, log, historias}`: a story count with no CEFR level, and no story or map place in the contracts carries one. So the Videos hub's "Suggested for your level" cannot match a playlist's `cefrLevel` to the learner honestly. feature_profile (`resolveLevel`) and feature_library (`tracksReading`) already read `levelResult['cefr']`, which nothing writes.

## What I am using meanwhile

`learnerCefrLevel` in feature_video reads `levelResult['cefr']` or `['level']` when present and otherwise returns null. With null, `rankFeed` ranks by % known alone (then playlists with videos, then registry order). No A1 is assumed.

## Order and branch

Order 577, branch `lane/feature_video/577`.
