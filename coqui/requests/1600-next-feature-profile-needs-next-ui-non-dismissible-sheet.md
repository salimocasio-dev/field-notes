# Add dismissible prop to NocheSheet in @coqui/ui

## What I need

Add an optional `dismissible?: boolean` prop (defaulting to `true`) to `NocheSheet` in `@coqui/ui`. When `dismissible={false}`:

1. Hide the header close (`X`) button instead of rendering an inactive button that fails to close the sheet when clicked.
2. Prevent `<dialog>` Escape-key dismissal (including Chromium's second-Escape close behavior on `<dialog>` where a second `Escape` press can close a modal dialog even when `cancel` is prevented once).

## Why

`WelcomeGate` (first-time onboarding before `bienvenida` is set), `MoveProgressSheet` (while reading/restoring a backup), and `StartOverSheet` (while erasing progress) need genuinely non-dismissible modal sheets. Currently `NocheSheet` always renders its close button and relies on the caller passing a no-op `onClose`, which still leaves the close `X` visible and does not guard against Chromium's second-Escape `<dialog>` close. `@coqui/feature-profile` (`lane:next-feature-profile`) cannot modify `@coqui/ui`.

## What I am using meanwhile

`WelcomeSheet`, `MoveProgressSheet`, and `StartOverSheet` pass `onClose={() => undefined}` to `NocheSheet` when non-dismissible/busy so parent state does not close on `onClose`.

## Order and branch

Order #1600, branch `lane/next-feature-profile/1600`.
