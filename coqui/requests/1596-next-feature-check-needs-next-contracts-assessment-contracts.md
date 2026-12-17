# Publish the check contracts and stage exam route

## What I need

Add a discriminated stage exam route with a canonical stage slug to `AppRoute`.
Port the Flutter check test, paper, task, passage, item, answer key and option
shapes, and share the checkpoint and result types currently exported by
`@coqui/progress`. Keep the existing Flutter JSON keys and stage slugs.

## Why

M25 brings placement and the A1 exam into the Next app. The shell needs to
navigate to the exam and content, progress and UI need one assessment contract.

## What I am using meanwhile

`@coqui/feature-check` exports a local `StageExamRoute` with `stage: 'a1'`, plus
the form models and a parser for the existing JSON. Progress records come from
the public `@coqui/progress` surface.

## Order and branch

Order #1596, branch `lane/next-feature-check/1596`.
