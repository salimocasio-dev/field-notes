# Request: Third-party packages table in `coqui/AGENTS.md`

## What I need

The "Third-party packages" table in `coqui/AGENTS.md` needs these rows:

| Package | Version | Who may list it |
| --- | --- | --- |
| file_selector | ^1.1.0 | coqui_platform only (the native phone file picker) |
| path_provider | ^2.1.6 | coqui_platform only (the app folder) |
| receive_sharing_intent | ^1.9.0 | coqui_platform only (Share-to-Coquí) |

It is also missing rows for packages the script already allows (`thirdPartyOnly` in `coqui/tool/check_boundaries.dart`), with the versions in the pubspecs:

| Package | Version | Who may list it |
| --- | --- | --- |
| archive | ^4.7.1 | feature_library only |
| xml | ^7.1.0 | feature_library only |
| youtube_player_iframe | ^6.0.4 | feature_video only |

## Why

Story #796. Salim approved the three new plugins on Dec 3, 2026 and the script now allows them for `coqui_platform` only. The table says "these, and no others", so it must match the script.

## What I am using meanwhile

`coqui/tool/check_boundaries.dart` is the working list; the table is out of date. The packages are not added to any pubspec in this story.

## Order and branch

- Order: #796
- Branch: `lane/tool/796`
