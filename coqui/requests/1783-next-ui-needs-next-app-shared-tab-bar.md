# Request: use the shared tab bar in the shell

## What I need
Replace the shell's private `TabBar` (`coqui-next/apps/coqui/src/shell/TabBar.tsx`) and its `.tab-*` and `.map-*` rules in `app.css` with `NocheTabBar` from `@coqui/ui`. It takes `selected`, `names` (one name per tab, the centre one being the Town's name), `course` and `onSelect`. It is a normal full-width block with its own padding, so the shell keeps what it already does around it: position it at the bottom edge, give it the 480 px maximum width and the stacking order. Delete the private copy once the swap is in.

## Why
The shared bar has the same geometry and keys as the shell's. It also leaves room for the tails of g, p and y and for accents in the tab names, which the private copy cuts, and it uses logical properties only.

## What I am using meanwhile
The shell keeps its identical private copy. Nothing in the app changes until the app lane makes the swap.

## Order and branch
Order `VP01 #1783`, branch `lane/next-ui/1783`.
