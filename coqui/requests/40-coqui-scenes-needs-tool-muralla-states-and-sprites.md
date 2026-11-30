# Request: `muralla` states & sprite export (Order 77 / #40)

1. ~~Append to `coqui/tool/ref/pp/states.json`:~~ **(Fulfilled in `#367` on `lane/tool/367`.)**
   - `{"id":"muralla/noche","kind":"set","page":"docs/proyecto/pixel/muralla-set.html","query":"?hora=noche"}`
   - `{"id":"muralla/tarde_noche","kind":"set","page":"docs/proyecto/pixel/muralla-set.html","query":"?hora=tarde_noche"}`
2. ~~Export `docs/proyecto/pixel/port/muralla-sprites.{png,txt}` via:~~ **(Fulfilled in `#372` on `lane/docs/372`.)**
   `COQUI_OUT=../../../../docs/proyecto/pixel/port flutter test tool/make_muralla_sprites_test.dart`

Reference dumps (`noche`, `tarde_noche`) are in `coqui/ref/pp/muralla/` (`node coqui/tool/ref/pp/check.js` passes).
