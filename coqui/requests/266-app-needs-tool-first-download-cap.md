# 266: app needs tool: a cap on the web app's first download

## What I need
`coqui/tool/check_sitio.mjs` fails the build when the first download is over 5,000,000 bytes. The first download is the total size of every `.js` file the app asks for under `/field-notes/app/` from page open until the map shows "UP NEXT · LA CASA". Count each file once, and count raw bytes as served (not gzip). That means `main.dart.js` plus every `main.dart.js_*.part.js` requested in that window. It runs in both CanvasKit passes. The script prints the total and the list of files on an INFO line, and fails with the total and the cap when the total is over the cap. The cap is one named constant near the top of the script (`FIRST_DOWNLOAD_CAP_BYTES = 5_000_000`).

## Why
Story #266, Done when: "`coqui/tool/check_sitio.mjs` fails the build when the first download exceeds a size set in the story." Measured on the branch of #266 with a `build_sitio.sh` build: the first visit asks for main.dart.js plus 18 deferred parts, 4,424,069 bytes raw (1,338,873 gzip). Before #266 it was main.dart.js alone, 7,575,706 bytes raw (2,232,859 gzip). 5,000,000 leaves about 13% headroom, so new scenes in a place the learner is not in never move it. Code added to the shell does.

## What I am using meanwhile
Nothing enforces it. The numbers above were taken by hand with a throwaway Playwright script modelled on check_sitio.mjs. It is not in the repo.

## Order and branch
#266, branch `lane/app+coqui_scenes/266`. Target lane: `lane:tool` (`coqui/tool/check_sitio.mjs`).
