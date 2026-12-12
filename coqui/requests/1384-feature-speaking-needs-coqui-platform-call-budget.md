## What I need

Coordinate owner approval for the call-token service to replace the per-person daily call limit and duration ceiling with authenticated monthly time. Keep the origin, allowlist, concurrency and abuse safeguards. Preserve due-first selectors across places from trusted catalog text, the beginner task and the final-minute goodbye. Confirm the relay and hosted partner settings before any separate live test.

## Why

#1384 items 3 and 5. The Worker design in `docs/proyecto/25-call-token-server.md` lines 24, 90, 129 and 168–175 specifies the relay cutoff, reordering and daily reservations. The token path in `coqui_platform/lib/src/call/call_session.dart` delegates to the token source and cannot set the hosted prompt from the screen.

## What I am using meanwhile

Only client timers were changed. The call still honors server refusals, including daily-limit errors. Tests use the scripted transport and fake clock. No service settings or credentials changed.

## Order and branch

#1384, lane/feature_speaking/1384-calls.
