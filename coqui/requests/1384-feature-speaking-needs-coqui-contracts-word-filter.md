## What I need

Add a Palabras navigation target for Speaking, Listening or a supplied set of due word IDs. Have the app route it and feature_words select the requested view, retaining the current word sheet for the return dates.

## Why

The approved Hablar dashboard links each tile to the corresponding collection. The review card combines due words across both skills. TabRoute currently carries only the tab ID.

## What I am using meanwhile

All three targets open Palabras through the existing tab route. The visible counts and the horizontal row use the actual progress store. No other package's internal state is accessed.

## Order and branch

#1384, lane/feature_speaking/1384.
