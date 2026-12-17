# Apply the selected course direction to the app root

## What I need

Pass the active language's direction to the rendered Noche root. Keep the
intentional left-to-right tab order while Arabic labels keep their own RTL text.

## Why

M38 #1609 selects Arabic from Me → Languages → Add Arabic in the production
bundle. The Words tab label and Words view are RTL, but `[data-noche-root]` has
`dir="ltr"` and computed direction `ltr` both immediately after selection and
after a cold reload. That root controls the direction inherited by the rest of
the interface.

## What I am using meanwhile

The standard browser suite asserts the real language change, RTL labels and
Words view, and persistence. It reports the reproduced root condition. Run
`pnpm --filter @coqui/acceptance test:strict` from `coqui-next` to fail on it.

## Order and branch

M38 #1609, `lane/next-e2e/1609`.
