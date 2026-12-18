# Request: use the shared switch row, segmented control, card and progress bar in Profile

## What I need
In the profile feature, replace its local switch rows, segmented controls, cards and progress bars with `NocheSwitchRow`, `NocheSegmented`, `NocheCard` and `NocheProgressBar` from `@coqui/ui`, and its section headings with `NocheSectionLabel`. The whole switch row is one switch button, the segmented control moves its selection with the arrow keys, and the progress bar takes `tone` and `thin`. Delete the local copies after the swap.

## Why
The shared pieces follow the Flutter `coqui_ui` numbers and mirror in rtl. Hand-made copies differ a little from each other, and several cut the tails of letters.

## What I am using meanwhile
The profile feature keeps its own versions. Nothing changes there until its lane makes the swap.

## Order and branch
Order `VP01 #1783`, branch `lane/next-ui/1783`.
