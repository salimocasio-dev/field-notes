# Request: Repaso's "Add a word" opens the add sheet

## What I need

In `feature_review`, Repaso's empty start button "Add a word" (`review-empty-back-button` with `RepasoStrings.addWord`, in `lib/src/ui/repaso_screen.dart`) goes to `AddWordRoute()` instead of `TabRoute('words')`.

`_words` is used by three buttons: "Add a word", and the two "back to Words" buttons (the empty start without words, and the end of a session). Only the "Add a word" button changes. The other two keep `TabRoute('words')`. Keep `session.leave()` before the move. Wait until `feature_words` answers the route (`860-coqui-contracts-needs-feature-words-phone-voice-and-add-word-route.md`); before that, the button would do nothing.

## Why

Story #706: the board's button leads to the add sheet, not to the Words tab.

## What I am using meanwhile

"Add a word" opens the Words tab (`TabRoute('words')`).

## Order and branch

- Order: #860
- Branch: `contracts/860`
