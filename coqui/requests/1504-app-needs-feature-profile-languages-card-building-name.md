# Request: the Your-languages card must show the current Town building name

## What I need
The active language's card in the Your-languages sheet (`feature_profile`, `lib/src/languages_data.dart`, about lines 180 to 183) shows the live Town place count but not the current building name. Show the current building name from `resolveTownPlaceProgress` on that card when `townPack` matches, as Me does.

## Why
The story's "Done when" asks for the place count and the current building name in Your languages, as on Me (for example `A1 · place 1 of 14 · Casa de la Familia` in Spanish).

## What I am using meanwhile
`app` passes `townPack` and `townEngine` to the sheet, so only the card's rendering is missing.

## Order and branch
Order `#1504`, branch `lane/app/1504`.
