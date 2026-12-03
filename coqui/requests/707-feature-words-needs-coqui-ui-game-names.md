# Request: The Spanish names of Repaso's games, as labels

## What I need

The names of Repaso's games as labels, one for each `RepasoGame`, in coqui_ui (next to `CoquiLabels.reviewTitle`), so that a screen outside Repaso can show them: the boards write them in Spanish (¿Cuál?, ¿Qué significa?, ¿Qué oyes?, Parejas, Dilo, Arma la frase).

## Why

Order #707: the word sheet of an added word has an "Appears in" row with a chip for each game the word can be asked in (`Noche-Palabra-Hoja`). The boards name the games in Spanish; `feature_words` may not hold Spanish text in its own code.

## What I am using meanwhile

English names in `feature_words/lib/src/wording.dart` (`WordsWording.gameName`): "Pick the picture", "What it means", "What you hear", "Match pairs", "Say it", "Build the sentence".

## Order and branch

- Order: #707
- Branch: `lane/feature_words/707`
