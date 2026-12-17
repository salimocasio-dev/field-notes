## What I need

A `useVideoShelf()` hook, with a provider slot, in `@coqui/wiring`. It supplies the `VideoShelfSource` that `@coqui/contracts` now publishes (`shelf` and `changes`). The videos feature implements the source; the shell passes it in; screens outside the videos feature read it through the hook and never import the videos feature.

This carries over the hook from the earlier request from the library feature (#1597). `useStorageSpace(name)` already exists, so nothing more is asked for storage.

## Why

The Library home shows the learner's saved and suggested videos. It may read them only through the shared `VideoShelfSource`, so it needs one way to get the source from the app.

## What I am using meanwhile

The library feature takes the source from its own service override (`LibraryExtraServices.videoShelf`), and shows no Videos shelf when none is given.

## Order and branch

Order #1705, branch `lane/next-contracts/1705`.
