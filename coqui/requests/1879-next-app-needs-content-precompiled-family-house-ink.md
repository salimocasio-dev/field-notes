## What I need

A runtime path in `@coqui/content` that loads the Family House pack without compiling and gating the Ink on the device. For example, `loadFamilyHouseQuests` could accept the compiled story JSON, produced and gated at build or CI time, and still return the same `LoadedFamilyHouseQuests`.

## Why

#1879 loads the pack at every Spanish start. The Ink compile and gate take about 2 to 4 seconds per call on a loaded Mac (measured 3.5, 4.1, 2.2 and 2.9 seconds, load average about 55), and will cost more on a phone.

## What I am using meanwhile

`@coqui/app` caches one load per reader for the page session, so a restart reuses the first load. The first Spanish start of a page still pays the full cost.

## Order and branch

#1879, lane/next-app/1879.
