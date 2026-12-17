# Pass dismissible through to NocheSheet in @coqui/feature-profile

## What I need

`NocheSheet` in `@coqui/ui` now takes `dismissible` (default true). When it is false the sheet has no close button, and Escape, the scrim and a drag do nothing. The three profile sheets still hand `NocheSheet` a no-op or guarded `onClose`, so they show a close button that does nothing. In `coqui-next/packages/features/profile/src/`:

- `welcome/WelcomeSheet.tsx`: pass its own `dismissible` prop on, with `dismissible={dismissible}` on `NocheSheet`, and pass `onClose` as it is instead of `dismissible ? onClose : () => undefined`.
- `backup/MoveProgressSheet.tsx`: pass `dismissible={!busy}` on `NocheSheet` (`busy` is the sheet's `useState` flag).
- `backup/StartOverSheet.tsx`: pass `dismissible={!busy}` on `NocheSheet` (same `busy` flag).

The `if (busy) return;` guards in `handleClose` can stay as a second line of defence.

## Why

Order #1600 asked for a non-dismissible sheet (first-run welcome, reading or restoring a backup, erasing progress). It is done in `@coqui/ui` under order #1699. The profile lane is the only place that can switch it on.

## What I am using meanwhile

Nothing is needed from this lane to merge the `@coqui/ui` change: the prop is optional and the default is unchanged. Until the profile lane makes the change above, those three sheets still show a dead close button while busy, as they do today.

## Order and branch

Order #1699, branch `lane/next-ui/1699`.
