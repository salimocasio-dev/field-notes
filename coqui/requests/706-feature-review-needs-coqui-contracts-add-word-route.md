# Request: a route that opens the add-word sheet

## What I need

An `AppRoute` that opens the Words tab's add sheet directly (the sheet where a word or a goal is added), so another screen can send the learner straight to it.

## Why

Story #706: Repaso's empty start offers "Add a word" (`docs/proyecto/noche/Noche-Repaso-Inicio.dc.html`, whose button leads to the add sheet).

## What I am using meanwhile

"Add a word" opens the Words tab (`TabRoute('words')`), where the learner opens the add sheet.

## Order and branch

- Order: #706 (review added words in Repaso)
- Branch: `lane/feature_review/706`
