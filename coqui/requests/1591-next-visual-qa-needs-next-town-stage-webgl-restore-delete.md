## What I need

Restore the production Three.js stage without issuing invalid resource deletions on the new WebGL context.

## Why

#1591 requires real context loss and clean restoration. On the unmodified Family House front camera, headless Chrome with SwiftShader reported `WebGL: INVALID_OPERATION: delete: object does not belong to this context` inside the Three.js renderer after `WEBGL_lose_context` restoration. At both 360×800 and 390×844, the stage received loss and restoration events and made new draws and successful picks. The invalid resource operation remains a rendering failure. The stage restoration handler refreshes lighting and replaces the backdrop before its first restored draw.

Run `pnpm --dir coqui-next --filter @coqui/town-visual-qa test` and inspect `browserErrors` and the `E_CONTEXT` lifecycle result for `family_house_front` in `report.json`. The harness observes a real `THREE.WebGLRenderer` through the public `createRenderer` option.

## What I am using meanwhile

The production restoration handler and Chrome's real WebGL loss extension. The QA command exits nonzero when the driver reports the invalid operation.

## Order and branch

#1591, `lane/next-visual-qa/1591`.
