# `@coqui/feature-town`

Coquí Town gameplay HUD, character creator, town map, room switcher, quests, and 3D stage host.

## Rules

- Imports `@coqui/*` only by public package name (`@coqui/contracts`, `@coqui/world`, `@coqui/ui`, `@coqui/wiring`, `@coqui/town-scenes`, `@coqui/town-overlays`, `@coqui/town-stage`, `@coqui/content`; `@coqui/testing` only in `test/**`).
- Uses only Noche CSS tokens (`--noche-*`) and `typeClass(...)` from `@coqui/ui`. Zero raw colors, zero red hues, zero raw `font-size` or `font-family`.
- Every CSS `transition` and `animation` has an exact-selector `@media (prefers-reduced-motion: reduce)` override.
- Zero per-frame React state updates; live walk positions stay in refs.
- Target-language captions and labels set `translate="no"`.
