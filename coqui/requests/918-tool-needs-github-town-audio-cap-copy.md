# Town audio workflow budget wording

## What I need

In `.github/workflows/town-audio.yml`, update the header comment to say that
the recorder enforces the shared $0.60 Wave 1 cap. Shorten the `batch` input
description to “Use Gemini Batch prices.”

## Why

Issue #918 raises the cumulative Wave 1 cap to $0.60 for batch 2. Both
workflow descriptions still cite $0.29, and the `batch` input description
uses that limit to describe the Standard estimate.

## What I am using meanwhile

The recorder enforces the approved cap. The tool README describes the
shared budget and both pricing routes.

## Order and branch

- Order #918 (`lane:tool`)
- Branch `lane/tool/918`
