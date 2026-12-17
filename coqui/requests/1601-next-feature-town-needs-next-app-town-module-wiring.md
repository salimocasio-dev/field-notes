# Register @coqui/feature-town in APP_MODULES and replace shell TownHome placeholder

## What I need

In M37 (`lane:next-app`), wire `@coqui/feature-town` into `@coqui/app`:

1. Register `createTownModule({ pack: run.extras.townPack, assets: host.stageAssets, onStartStageExam })` in `APP_MODULES` (`coqui-next/apps/coqui/src/modules/registry.ts`).
2. Replace the minimal `TownHome` placeholder in `coqui-next/apps/coqui/src/shell/Shell.tsx` once `@coqui/feature-town` owns `tabRoute('town')`, `tabRoute('map')`, and `placeRoute`.
3. Pass `onStartStageExam` to open `@coqui/feature-check` DELE A1 stage exam when the learner triggers `Take A1 DELE exam` (`A1StageExamHandoff`).
4. Ensure `CoquiServices` provides `townPack`, `storageSpace('town')`, `townEngine`, `progressStore`, `clipPlayer`, `speechListener`, `phoneVoice`, `wordDictionary`, and `townStageFactory` (`createDefaultTownStageFactory({ pack })` when using Three.js).
5. Forward world session methods on `AppTownEngine` (`familyHouse`, `dispatchFamilyHouse`, `setFamilyHouseSpeechAvailable`, `commitFamilyHouseSleep`, `a1ExamHandoff`, `canMoveOut`, `completeMoveOut`, `startA1DuePrompt`, `startA1ExtraIntroPrompt`, `dailyState`, `priceOf`, `isItemUnlocked`, `companionNpc`, `pendingA1ExtraIntroIds`) so `@coqui/feature-town` can use `AppTownEngine`'s inner `TownWorldEngine` directly without relying on its local fallback runner.

## Why

Story #1601 (`lane:next-feature-town`) cannot modify `coqui-next/apps/coqui/**` or `@coqui/contracts`, so `createTownModule(options)` exposes `TownAppModule` (`id: 'town'`, `chrome: 'tabBar'`, owning `tabRoute('town')`, `tabRoute('map')`, and `placeRoute`) and a typed `onStartStageExam?: (handoff: A1StageExamHandoff) => void` callback ready for M37 wiring.

## What I am using meanwhile

`TownEntryScreen` renders all Town modes (`firstCreator`, `room`, `map`, `editCreator`, `growUpSendOff`, `growUpCreator`) using `useTownPack()` and `CoquiProvider` hooks, and exposes `onStartStageExam` cleanly without unsafe casts on `AppRoute`.

## Order and branch

Order #1601, branch `lane/next-feature-town/1601`.
