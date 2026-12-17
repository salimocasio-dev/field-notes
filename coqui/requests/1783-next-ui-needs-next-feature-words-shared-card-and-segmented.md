# Request: use the shared card, chip and segmented control in Words

## What I need
In the words feature, replace its local cards, chips and segmented controls with `NocheCard`, `NocheChip` and `NocheSegmented` from `@coqui/ui`. A card with `onPress` is one button, so its content must be text and icons only. A segmented control with a skill tab list uses `role="tablist"`. Delete the local copies after the swap.

## Why
The shared pieces follow the Flutter `coqui_ui` numbers, are at least 48 px to touch, and mirror in rtl.

## What I am using meanwhile
The words feature keeps its own versions. Nothing changes there until its lane makes the swap.

## Order and branch
Order `VP01 #1783`, branch `lane/next-ui/1783`.
