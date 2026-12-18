## What I need

Let the `noche.orange` rule of next-guardrails accept `--noche-next` on the data highlights of the Palabras board, next to the one orange next-action button of the screen: the due-today count, the Today bar and its value in the bar chart, and the "back today" line of a word row. Today the rule allows one orange selector per screen and flags the others.

## Why

Story #1787 (visual parity of the Words tab with Flutter). `docs/proyecto/noche/Noche-Palabras.dc.html` and the Flutter `feature_words` (`NocheColors.next`) both draw those spots orange, and the next port cannot match them while the rule forbids it.

## What I am using meanwhile

`--noche-listening` (blue) for the due-today count, the Today bar and its value, and the "back today" row line, as the port had before. The field caret is also blue. When the rule allows them, switching is a change of those few declarations in `coqui-next/packages/features/words/src/words.css`.

## Order and branch

Story #1787, branch `lane/next-feature-words/1787`.
