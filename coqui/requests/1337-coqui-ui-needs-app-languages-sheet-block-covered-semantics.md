# Request: the Languages sheet must block the semantics of the page it covers

## What I need
`app` shows `NocheSheetOverlay` (the Languages sheet, `LanguagesRoute`) so that its `BlockSemantics` covers the page beneath: either as a later sibling in the same `Stack` as the page, or with the covered page wrapped in an always-present `ExcludeSemantics` / `ExcludeFocus` that is toggled while the sheet shows. Add an app regression test: Tab, Shift+Tab and Enter, plus a screen-reader tap, while the sheet is open never reach "Start review".

## Why
The overlay sits inside its own container there, so a screen reader can still tap the covered controls. That predates this story; the keyboard path was closed in `coqui_ui` by this story.

## What I am using meanwhile
The `coqui_ui` focus scope of `NocheSheetOverlay` traps Tab, Shift+Tab and Enter, and `Pressable` no longer takes accessibility focus actions.

## Order and branch
Order `#1337`, branch `lane/coqui_ui/1337`.
