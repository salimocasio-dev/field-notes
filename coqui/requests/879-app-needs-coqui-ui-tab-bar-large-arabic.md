# app needs coqui_ui: the tab bar to hold Arabic names at large text

## What I need

`NocheTabBar` to fit Arabic labels at any text size, either by capping its own text scale or by growing.

## Why

At text scale 2, with `script: 'Arab'`, the bar's inner column overflows by 16 pixels at the bottom. At 1.3 it fits.
The bar is now under the app's home screen, where the layout must not overflow.

## What I am using meanwhile

The shell caps the bar's text scale at 1.3 for Arabic only (`lib/src/shell.dart`); other scripts scale as before.

## Order and branch

879, `lane/app/879`.
