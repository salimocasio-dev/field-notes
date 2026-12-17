## What I need

For #1732, expose a renderer-neutral timed action with a unique instance ID,
typed actor and room targets, and optional vessel, gear and second-actor
references. Signal prop contact and ownership transfer at the authored beat,
and provide one terminal outcome on finish, cancel, interruption or disposal.
Keep the immediate stage acknowledgement and distinguish a one-shot motion
from a sustained pose. Define a completion fallback for unavailable clips and
reduced motion.

## Why

Water and juice need one held vessel through the last sip. A handoff must bind
the actual giver, recipient and room prop, with the prop changing hands once at
contact. The game owns inventory and progress. For example, the water clip
finishes before the existing juice offer resumes, and a decline skips the
second drink.

## What I am using meanwhile

The private preparation inventory pairs named clips with verified source and
output hashes. Drink and handoff demonstrations are staged as motion references.

## Order and branch

#1731, `lane/next-asset-pipeline/1731`.
