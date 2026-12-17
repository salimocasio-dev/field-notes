## What I need

Promote or align shared Noche UI primitives (`NocheCard`, `NocheBarChart`, `NocheSegmented`, `NocheStageBar`, `NocheSectionLabel`, `NocheField`, `CoquiLabels`) in `@coqui/ui` once cross-feature reuse is needed.

## Why

`@coqui/ui` currently exports `NocheScreen`, `NocheSheet`, `NocheNextButton`, `NochePill`, `NocheOutlineButton`, `NocheTextButton`, `NocheIconButton`, `CourseText`, `NocheCaption`, and typography/color/motion tokens, but does not yet export card, bar chart, segmented control, stage bar, section label, or text field primitives needed by `@coqui/feature-words`.

## What I am using meanwhile

Local Noche-token-compliant stand-in primitives in `coqui-next/packages/features/words/src/word-parts.tsx` and `COQUI_LABELS` in `coqui-next/packages/features/words/src/wording.ts` styled strictly with `@coqui/ui` CSS tokens (`--noche-*`) and `typeClass(...)`.

## Order and branch

- Issue #1594 (`lane/next-feature-words/1594`)
