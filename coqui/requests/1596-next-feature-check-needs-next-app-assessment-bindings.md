# Bind the assessment module in M37

## What I need

Register `createCheckModule` with full chrome. Bind the level check route and,
after the shared route lands, the A1 exam route. Give the factory the active
language's level-check JSON and A1 `StageExamLoader` output, placement and exam
sound-test clip IDs and picture resolver. Provide `townPack` and `storageSpace`
through wiring so restored sessions are read from the original `feature_check`
space. Register assessment recordings in the same playback catalog
used by `CoquiProvider`. Pass the active language's real progress store.

The Spanish A1 scripts currently identify unrecorded clips. Connect published
recordings when available. Pass the loader result intact so missing exam
recordings prevent a sitting from starting. The unscored sound check alone
can use a tone instead.

## Why

M25 ports the runners. M37 owns shell routing, active content and media
registration, and feature storage. The learner needs these services to sit the
existing forms in the app.

## What I am using meanwhile

The module accepts caller-supplied form, media and placement inputs. It reads
navigation, clock, RNG, progress, ClipPlayer, SpeechListener, scoped storage
and the Town pack through wiring. The storage fallback prefixes keys by
feature and language. Specs exercise the original forms with fake media.

## Order and branch

Order #1596, branch `lane/next-feature-check/1596`.
