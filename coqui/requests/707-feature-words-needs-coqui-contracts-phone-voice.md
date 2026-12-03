# Request: Speak a text with the phone's own voice

## What I need

An optional capability, in the way `VariableSpeedClipPlayer` and `LevelProgressStore` are optional (a separate interface, so no existing implementation breaks), that speaks a text in the course's recognition locale (`Language.recognitionLocale`) with the phone's own voice:

1. It works offline and costs nothing.
2. It says whether a voice exists for that locale on this phone, before anything is spoken, so a screen can hide its speaker button when there is none.
3. It speaks one text at a time, and can be stopped.

It is implemented by `coqui_platform` and reached from `Services` (the same way `Services.clips` is), with a fake in `coqui_testing`.

## Why

Order #707: a word the course does not know goes into Repaso with a meaning the learner types, and the boards (`Noche-Palabra-Agregar`, `Noche-Palabra-Hoja`) give it a speaker button with "Phone's voice" under it. Without this capability a word the course has no recording for cannot be heard.

## What I am using meanwhile

Words the course has no clip for show no speaker button, in the add sheet and in the word sheet. A word the course has a recording for (its `solo` clip) shows the speaker and plays that clip through `Services.clips`.

## Order and branch

- Order: #707
- Branch: `lane/feature_words/707`
