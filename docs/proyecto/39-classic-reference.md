# 39. Classic: what it was and where to find it

> **For our own use.** Classic is leaving the live code. This page is how we read it again. Salim, Dec 3, 2026: "i dont have users to save classic for it needs to be just information for our own use, not inside the live code base." On Dec 8, 2026 he picked "Start now, in steps" (epic #789).

## The tag

- Tag: `classic-final`, on `main` commit `d853017b97f6c61f7488499a543bd961f63d2d82` (`d853017b`), Dec 8, 2026.
- It is the last `main` commit that holds all of Classic. Every path below is whole at that tag.
- If any Classic path changes on `main` before the removal step lands, the removal step moves the tag to the last commit before it removes anything, and updates this line.

## What Classic was

Classic was the first Flutter course, the A1 one ported from the old `historia/` JavaScript site. The learner opened a home map of ten places, picked a place, and played its stories: forty pixel scenes, step by step, with Listen mode and speaking turns. Town replaced it as the app's home (Dec 3, 2026), and nobody uses Classic, so it leaves the live code.

## Where each part lives at the tag

| Path at `classic-final` | Files | What it is |
| --- | --- | --- |
| `coqui/packages/features/feature_map/` | 63 | The home map, the Today card, the place sheet. Replaced `pixel/mapa.js`, `mapa.html` and the map parts of `app.html`. |
| `coqui/packages/features/feature_story/` | 297 | The story game: the step runner, the play screen, Listen mode, speaking turns. Replaced `juego.js` and `index.html`. |
| `coqui/packages/core/coqui_scenes/` | 698 | One folder per scene (its set and its scene) and the pictures other features asked for. Replaced `historia/escenas/*.js`, `pixel/*-set.html`, `miniatura` and `panelW`. |
| `coqui/packages/coqui_story_checks/` | 160 | Every scene's play-every-path and sheet-rules checks. Never a dependency of `app`. |
| `coqui/app/assets/previa/` | 86 | The bundled course: `curso.json` (the places and their stories, in order) and 85 story files in `cuentos/`. Made by `coqui/tool/make_previa.py`, read by `coqui/app/lib/src/previa.dart`. |
| `coqui/ref/` | 7,907 | Reference data made from the old JavaScript: `escenas/`, `pantallas/`, `pp/`, `sprites/`, `trazas/`, `ctx/`, `progress/`. Made by the scripts in `coqui/tool/ref/`. |

The shell wires Classic in at `coqui/app/lib/src/modules.dart` and `coqui/app/lib/src/switches.dart`. The old JavaScript site under `historia/` is not part of this: it stays on `main`, frozen.

## How to read it again

From the repo root, after `git fetch --tags origin`:

```
git show classic-final:<path>                         # one file, e.g. git show classic-final:coqui/app/assets/previa/curso.json
git ls-tree -r --name-only classic-final -- <path>    # every file under a folder
git diff classic-final main -- <path>                 # what changed since
git worktree add ../classic classic-final             # the whole tree, to run it (remove it after with: git worktree remove ../classic)
```

In the worktree, Classic runs the way it did: `cd coqui && flutter pub get && dart run tool/make_scenes.dart`, then `flutter run -d chrome` in `coqui/app`, or a feature on its own with `flutter run -d chrome -t tool/dev_main.dart`.

## The steps

1. This page and the tag (`lane:docs`).
2. The shell stops opening Classic (`lane:app`).
3. The Classic packages and files leave the live code, lane by lane. Epic #789 lists them.
