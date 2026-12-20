## What I need

Keep the Family House test build opt-in. Coordinate activation with the app
and stage owners after the offline acceptance run. Select the prepared body
by saved appearance, NPCs by role, and animals by their scene model IDs
using the test build's `house-profile.json`. Dressed actors already include
their hair and accessories. Resolve motion through the stage's
`actionClipResolver`, using the current step, selected prop and actor.
Apply grip and hair curves only to matching morph targets. Reuse room
props and anchors. Do not fetch missing motion from the network.

## Why

The migration starter and its frozen receipts must remain reproducible.
The separate test profile carries new IDs and timings. Activating them
requires the app and stage owners to verify live contacts, audio and
resource cleanup before any release decision.

## What I am using meanwhile

The private test starter includes the current app, original starter files,
the house profile and shared tracks. The pipeline checks the real stage
binder and the offline quest graph separately. The shipping resolver and
signed artifacts remain unchanged.

## Order and branch

#1738 on `lane/next-asset-pipeline/1738`. See #1739 for playable acceptance
and #1751 for app registration.
