import type * as TownScenes from '@coqui/town-scenes';
import {
  slotForStep,
  townItemProgressKey,
  townSaveToJson,
  type TownEngine,
} from '@coqui/contracts';
import { getTownScene, worldPointToLayout } from '@coqui/town-scenes';
import { HOUSE_DRAWS, TownWorldEngine } from '@coqui/world';
import { act, fireEvent, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  LocalFamilyHouseRunner,
  resolveShopCatalogIds,
  wasFamilyHouseSpeechAccepted,
} from '../src/engine-bridge.ts';
import {
  CaptionAndTurnDock,
  readQuietMode,
  TOWN_WORDING,
  TownEntryScreen,
} from '../src/index.ts';
import {
  createTownTestEnv,
  FakeWordDictionary,
  loadActiveSpanishTownPack,
  makeAdultTownSave,
  makeKidTownSave,
  openRoomTargets,
  renderWithCoqui,
  tapRoomTarget,
  WrappedAppTownEngine,
} from './fixtures.ts';
import { porchMode, type PorchMode } from './porch-scene-modes.ts';
import {
  FAMILY_HOUSE_FRONT_PORCH_BINDINGS,
  familyHouseStandPoint,
} from '../src/family-house-targets.ts';

vi.mock('@coqui/town-scenes', async (importOriginal) => {
  const original = await importOriginal<typeof TownScenes>();
  const modes = await import('./porch-scene-modes.ts');
  return {
    ...original,
    getTownScene: (roomId: string) => modes.applyPorchMode(original.getTownScene(roomId)),
  };
});

afterEach(() => {
  porchMode.value = 'floor';
});

/** The stage id of each bound porch target as the (possibly patched) scene gives it. */
function boundStageIds(): readonly {
  readonly bindingId: string;
  readonly anchorId: string;
  readonly stageId: string;
  readonly touchAreaId: string | null;
  readonly interactive: boolean;
}[] {
  const scene = getTownScene('family_house_front');
  return FAMILY_HOUSE_FRONT_PORCH_BINDINGS.map((binding) => {
    const anchor = scene?.props.find((prop) => prop.id === binding.sceneAnchorPropId);
    if (anchor === undefined) throw new Error(`no anchor prop for ${binding.id}`);
    return {
      bindingId: binding.id,
      anchorId: anchor.id,
      stageId: anchor.touchAreaId ?? anchor.id,
      touchAreaId: anchor.touchAreaId,
      interactive: anchor.interactive,
    };
  });
}

function readHouseScript(engine: TownEngine): Readonly<Record<string, unknown>> {
  const raw = engine.exportSave().worldFlags['quest.family_house'];
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) return {};
  const script = (raw as Readonly<Record<string, unknown>>)['scriptState'];
  return typeof script === 'object' && script !== null && !Array.isArray(script)
    ? (script as Readonly<Record<string, unknown>>)
    : {};
}

describe('AppTownEngine wrapper parity, Quiet-Mode audio & Zero-Dead-Tap word popovers', () => {
  it('saves character creation via writeExternalSave, never loops back to creator on remount, and never rolls back engine state', async () => {
    const pack = await loadActiveSpanishTownPack();
    const env = createTownTestEnv({ pack });
    const wrapped = new WrappedAppTownEngine(env.townEngine);
    expect(wrapped instanceof TownWorldEngine).toBe(false);

    const services = { ...env.services, townEngine: wrapped };
    const first = renderWithCoqui(
      services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );

    expect(screen.getByRole('heading', { name: TOWN_WORDING.creatorTitle })).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.bodyKidOveralls }));
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.startButton }));

    await waitFor(() => {
      expect(wrapped.externalWrites.length).toBeGreaterThanOrEqual(1);
      expect(wrapped.exportSave().worldFlags['characterCreated']).toBe(true);
    });

    // Subsequent engine dispatch preserves characterCreated in the engine's single record.
    wrapped.dispatch({ type: 'setQuietMode', enabled: false });
    expect(wrapped.exportSave().worldFlags['characterCreated']).toBe(true);
    first.unmount();

    // Remounting goes straight to the room (no creator loop) and never calls loadSave from stale store.
    const loadCountBefore = wrapped.loadSaveCalls.length;
    renderWithCoqui(services, <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />);
    expect(
      screen.queryByRole('heading', { name: TOWN_WORDING.creatorTitle }),
    ).not.toBeInTheDocument();
    expect(wrapped.loadSaveCalls.length).toBe(loadCountBefore);
  });

  it('runs Family House quests, DELE A1 exam handoff, Grow-Up move-out, and shop on a wrapped TownEngine', async () => {
    const pack = await loadActiveSpanishTownPack();
    const kidSave = makeKidTownSave();
    const env = createTownTestEnv({
      pack,
      initialSave: kidSave,
      seedProgress: (progress) => {
        for (const item of Object.values(pack.items)) {
          if (item.level === 'a1' && item.isCore && !item.tags.has('quest_lookup')) {
            progress.markMet(townItemProgressKey(item));
          }
        }
      },
    });
    const wrapped = new WrappedAppTownEngine(env.townEngine, kidSave);
    expect(wrapped instanceof TownWorldEngine).toBe(false);

    const onStartStageExam = vi.fn();
    const services = { ...env.services, townEngine: wrapped };
    const { unmount } = renderWithCoqui(
      services,
      <TownEntryScreen
        route={{ type: 'tabRoute', tab: 'town' }}
        onStartStageExam={onStartStageExam}
      />,
    );

    // 1. DELE A1 exam button appears and fires handoff on wrapped engine
    const examBtn = await screen.findByRole('button', {
      name: TOWN_WORDING.takeA1DeleExamButton,
    });
    fireEvent.click(examBtn);
    expect(onStartStageExam).toHaveBeenCalledWith({
      kind: 'stageExam',
      stage: 'a1',
      format: 'dele',
    });

    // 2. Family House goal ring + beat playback + speech turn work on wrapped engine
    expect(screen.getByRole('button', { name: /^Goal:/i })).toBeInTheDocument();
    tapRoomTarget(/Talk to Mami/i);
    await waitFor(() => {
      expect(screen.getByTestId('town-mic-wrap')).toBeInTheDocument();
    });

    // 3. Grow-Up move-out persists adult home via writeExternalSave on wrapped engine
    env.progressStore.markA1Done();
    await waitFor(() => {
      expect(screen.getByRole('heading', { name: TOWN_WORDING.growUpTitle })).toBeInTheDocument();
    });
    fireEvent.click(
      screen.getByRole('button', { name: TOWN_WORDING.growUpChooseOutfitButton }),
    );
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.growUpMoveOutButton }));
    await waitFor(() => {
      expect(wrapped.state.currentBuildingId).toBe('home');
      expect(wrapped.exportSave().worldFlags['movedOut']).toBe(true);
    });
    unmount();

    // 4. Shop catalog populates on wrapped engine using authoritative world.dailyState.shopStock without rerolling
    const shopSave = makeAdultTownSave({
      currentBuildingId: 'grocery_store',
      currentRoomId: 'grocery_interior',
    });
    const shopEnv = createTownTestEnv({ pack, initialSave: shopSave, a1Done: true });
    const expectedStock = shopEnv.townEngine.dailyState.shopStock['grocery_store'] ?? [];
    expect(expectedStock.length).toBeGreaterThan(0);
    const wrappedShop = new WrappedAppTownEngine(shopEnv.townEngine, shopSave);
    expect(resolveShopCatalogIds(wrappedShop, wrappedShop.exportSave(), wrappedShop.state)).toEqual(
      expectedStock,
    );
    // Repeated reads across snapshot updates must stay identical (never reroll)
    wrappedShop.dispatch({ type: 'setQuietMode', enabled: true });
    wrappedShop.dispatch({ type: 'setQuietMode', enabled: false });
    expect(resolveShopCatalogIds(wrappedShop, wrappedShop.exportSave(), wrappedShop.state)).toEqual(
      expectedStock,
    );
    renderWithCoqui(
      { ...shopEnv.services, townEngine: wrappedShop },
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.shopItemsButton }));
    expect(screen.queryByText(TOWN_WORDING.shopEmpty)).not.toBeInTheDocument();
    expect(screen.getAllByRole('button', { name: TOWN_WORDING.buyAction }).length).toBe(
      expectedStock.length,
    );
  });

  it('reconstructs pending beats for older Family House saves and preserves check/spoken learning outcomes on wrapped TownEngine', async () => {
    const pack = await loadActiveSpanishTownPack();
    const legacySave = makeKidTownSave({
      currentBuildingId: 'family_house',
      currentRoomId: 'family_house_kitchen',
      worldFlags: {
        characterCreated: true,
        lifeStage: 'a1_kid',
        movedOut: false,
        a1Stage: 'a1_1',
        'quest.family_house': {
          questNumber: 9,
          scriptState: { scriptVersion: 4, step: 'q9HungryChoice' },
        },
      },
    });
    const env = createTownTestEnv({ pack, initialSave: legacySave });
    const wrapped = new WrappedAppTownEngine(env.townEngine, legacySave);
    const runner = new LocalFamilyHouseRunner();
    const deps = {
      engine: wrapped,
      pack,
      progress: env.progressStore,
      store: env.townSpaceStore,
      clock: env.host.clock,
      rng: env.services.rng,
    };

    // Older q9HungryChoice save (no headlessPhase/headlessBeats) reconstructs pending prompt beats instead of stalling.
    const initialView = runner.view(deps);
    expect(initialView?.step).toBe('q9HungryChoice');
    expect(initialView?.playback).not.toBeNull();
    while (runner.view(deps)?.playback !== null) {
      const view = runner.view(deps);
      if (view === null || view.playback === null) break;
      expect(
        runner.apply(deps, view.cue, {
          kind: 'played',
          lineKey: view.playback.lineKey,
          clipId: view.playback.clipId,
        }),
      ).toBe(true);
    }
    const turnView = runner.view(deps);
    expect(turnView?.choices).toEqual(['yes', 'no']);
    if (turnView !== null) {
      expect(runner.apply(deps, turnView.cue, { kind: 'choice', option: 'yes' })).toBe(true);
    }
    expect(runner.view(deps)?.step).toBe('q9TakeGuineo');

    // Fallback runner also preserves result.check ear assessments and taughtLedger on due words.
    const windowItem = pack.items['item_window'];
    expect(windowItem).toBeDefined();
    if (windowItem !== undefined) {
      const windowKey = townItemProgressKey(windowItem);
      const checkEnv = createTownTestEnv({
        pack,
        seedProgress: (progress) => {
          progress.markMet(windowKey);
        },
      });
      const checkSave = makeKidTownSave({
        currentBuildingId: 'family_house',
        currentRoomId: 'family_house_front',
        worldFlags: {
          characterCreated: true,
          lifeStage: 'a1_kid',
          movedOut: false,
          a1Stage: 'a1_1',
          'quest.family_house': {
            questNumber: 7,
            scriptState: { scriptVersion: 4, step: 'q7CheckVentana' },
            taughtLedger: { [windowKey]: { quest: 1, atMs: checkEnv.host.clock.nowMs() } },
          },
        },
      });
      checkEnv.townEngine.loadSave(checkSave);
      const wrappedCheck = new WrappedAppTownEngine(checkEnv.townEngine, checkSave);
      const checkRunner = new LocalFamilyHouseRunner();
      const checkDeps = {
        engine: wrappedCheck,
        pack,
        progress: checkEnv.progressStore,
        store: checkEnv.townSpaceStore,
        clock: checkEnv.host.clock,
        rng: checkEnv.services.rng,
      };
      const drainCheckPlayback = (): void => {
        while (checkRunner.view(checkDeps)?.playback !== null) {
          const view = checkRunner.view(checkDeps);
          if (view === null || view.playback === null) break;
          checkRunner.apply(checkDeps, view.cue, {
            kind: 'played',
            lineKey: view.playback.lineKey,
            clipId: view.playback.clipId,
          });
        }
      };
      drainCheckPlayback();
      const wrongView = checkRunner.view(checkDeps);
      if (wrongView !== null) {
        checkRunner.apply(checkDeps, wrongView.cue, { kind: 'door', id: 'door_to_living' });
      }
      drainCheckPlayback();
      const shutterView = checkRunner.view(checkDeps);
      if (shutterView !== null) {
        checkRunner.apply(checkDeps, shutterView.cue, { kind: 'prop', id: 'porch_shutters' });
      }
      drainCheckPlayback();
      expect(checkRunner.view(checkDeps)?.step).toBe('q7CloseWindow');
      expect(checkEnv.progressStore.word(windowKey)?.ear).toMatchObject({
        n: 1,
        bien: 0,
        fallos: 1,
      });
      expect(wrappedCheck.exportSave().worldFlags['quest.family_house']).toMatchObject({
        taughtLedger: { [windowKey]: { quest: 7, atMs: checkEnv.host.clock.nowMs() } },
      });
    }
  });

  it('keeps audio playing in quiet mode, shows Quiet toggle only beside mic on speaking turns, and never persists quiet mode on mic-unavailable', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeAdultTownSave({
      currentBuildingId: 'town_square',
      currentRoomId: 'plaza_square',
    });
    const env = createTownTestEnv({ pack, initialSave: save, a1Done: true });
    await env.townSpaceStore.write('town_save', JSON.stringify(townSaveToJson(save)));

    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );

    // Idle room: Quiet toggle must NOT appear on top HUD (Doc 34 §0.2)
    expect(
      screen.queryByRole('button', { name: TOWN_WORDING.quietModeOffSemantic }),
    ).not.toBeInTheDocument();
    expect(
      screen.queryByRole('button', { name: TOWN_WORDING.quietModeOnSemantic }),
    ).not.toBeInTheDocument();

    // Turn on quiet mode and start a listening challenge with a clip -> audio MUST still play!
    env.townEngine.dispatch({ type: 'setQuietMode', enabled: true });
    const recordedClip = [...pack.recordedClipIds][0] ?? 'clip_test';
    env.townEngine.startListeningChallenge({
      targetWordId: 'item_water',
      promptText: '¿Dónde está el agua?',
      clipId: recordedClip,
      optionItemIds: ['item_water', 'item_juice', 'item_door'],
    });
    await waitFor(() => {
      expect(
        env.host.clipPlayer.calls.some((call) => call.kind === 'play' && call.clipId === recordedClip),
      ).toBe(true);
    });

    // Turn off quiet mode and start a speaking challenge -> Quiet toggle appears beside mic!
    env.townEngine.dispatch({ type: 'setQuietMode', enabled: false });
    env.townEngine.startSpeakingChallenge({
      targetWordId: 'item_water',
      promptText: '¿Qué quieres?',
    });
    await waitFor(() => {
      const micWrap = screen.getByTestId('town-mic-wrap');
      expect(
        within(micWrap).getByRole('button', { name: TOWN_WORDING.quietModeOffSemantic }),
      ).toBeInTheDocument();
    });

    // Mic unavailable shows calm message and does NOT persist town_quiet_mode='true'
    env.host.speechListener.isAvailable = false;
    fireEvent.click(screen.getByRole('button', { name: /Microphone/i }));
    await waitFor(() => {
      expect(screen.getByText(TOWN_WORDING.micUnavailable)).toBeInTheDocument();
    });
    expect(readQuietMode(env.townSpaceStore)).toBeNull();
  });

  it('lets an A1 learner turn Quiet mode off from the dock after enabling it during a speaking turn', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeKidTownSave({
      currentBuildingId: 'family_house',
      currentRoomId: 'family_house_front',
    });
    const env = createTownTestEnv({ pack, initialSave: save, a1Done: false });
    await env.townSpaceStore.write('town_save', JSON.stringify(townSaveToJson(save)));

    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );

    // Idle A1 room with quiet mode off: no Quiet button visible
    expect(
      screen.queryByRole('button', { name: TOWN_WORDING.quietModeOffSemantic }),
    ).not.toBeInTheDocument();
    expect(
      screen.queryByRole('button', { name: TOWN_WORDING.quietModeOnSemantic }),
    ).not.toBeInTheDocument();

    // Start an A1 speaking turn -> Quiet toggle appears beside the mic
    env.townEngine.startSpeakingChallenge({
      targetWordId: 'item_water',
      promptText: '¿Qué quieres?',
    });
    const quietOffBtn = await screen.findByRole('button', {
      name: TOWN_WORDING.quietModeOffSemantic,
    });
    fireEvent.click(quietOffBtn);

    // Turning Quiet on persists true and shows the "Quiet mode on" exit toggle in the dock
    await waitFor(() => {
      expect(env.townEngine.state.quietMode).toBe(true);
      expect(readQuietMode(env.townSpaceStore)).toBe(true);
      expect(
        screen.getByRole('button', { name: TOWN_WORDING.quietModeOnSemantic }),
      ).toBeInTheDocument();
    });

    // Tapping "Quiet mode on" turns quiet mode back off, persists false, and hides the idle button
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.quietModeOnSemantic }));
    await waitFor(() => {
      expect(env.townEngine.state.quietMode).toBe(false);
      expect(readQuietMode(env.townSpaceStore)).toBe(false);
      expect(
        screen.queryByRole('button', { name: TOWN_WORDING.quietModeOnSemantic }),
      ).not.toBeInTheDocument();
    });
  });

  it('prevents dead taps in word popovers: hides replay when unplayable and uses PhoneVoice fallback when available', async () => {
    const pack = await loadActiveSpanishTownPack();
    const dictionary = new FakeWordDictionary('es', {
      sereno: [{ headword: 'sereno', meaning: 'serene' }],
    });
    const env = createTownTestEnv({ pack, dictionary });

    // Case 1: phoneVoice cannot speak & word only has dictionary meaning (no recorded clip) -> NO replay button
    env.host.phoneVoice.supportedLocales.delete(pack.language.recognitionLocale);
    const onPlayClip = vi.fn();
    const firstRender = renderWithCoqui(
      env.services,
      <CaptionAndTurnDock
        pack={pack}
        dictionary={dictionary}
        phoneVoice={env.host.phoneVoice}
        roomId="family_house_front"
        quietMode={true}
        activePrompt={null}
        activeCaptionText="sereno"
        activeSpeakerId="mama"
        activeClipId={null}
        lockedNotice={TOWN_WORDING.lockedInteractionHint}
        familyHouse={null}
        speechListener={env.host.speechListener}
        speechUnavailableMessage={null}
        micFeedbackState={null}
        onPlayClip={onPlayClip}
        onReplayLine={() => {}}
        onToggleQuietMode={() => {}}
        onWalkAway={() => {}}
        onSelectListeningOption={() => {}}
        onSelectQuietBubble={() => {}}
        onConfirmWrongItem={() => {}}
        onRetrySpeaking={() => {}}
        onSubmitSpeech={() => Promise.resolve()}
        onFamilyHouseChoice={() => {}}
        onUseHeldItem={() => {}}
        onSleepAtBedtime={() => {}}
        onReturnToMap={() => {}}
      />,
    );

    // Locked notice renders in UI-language status outside target-language NocheCaption
    const lockedEl = screen.getByText(TOWN_WORDING.lockedInteractionHint);
    expect(lockedEl.closest('[translate="no"]')).toBeNull();

    const serenoButton = await screen.findByRole('button', { name: 'sereno' });
    fireEvent.click(serenoButton);
    expect(screen.getAllByText('sereno — serene').length).toBeGreaterThan(0);
    expect(
      screen.queryByRole('button', { name: TOWN_WORDING.wordBubbleReplaySemantic }),
    ).not.toBeInTheDocument();

    // Case 2: phoneVoice CAN speak -> replay button appears and actually speaks the word!
    firstRender.unmount();
    env.host.phoneVoice.supportedLocales.add(pack.language.recognitionLocale);
    renderWithCoqui(
      env.services,
      <CaptionAndTurnDock
        pack={pack}
        dictionary={dictionary}
        phoneVoice={env.host.phoneVoice}
        roomId="family_house_front"
        quietMode={true}
        activePrompt={null}
        activeCaptionText="sereno"
        activeSpeakerId="mama"
        activeClipId={null}
        lockedNotice={null}
        familyHouse={null}
        speechListener={env.host.speechListener}
        speechUnavailableMessage={null}
        micFeedbackState={null}
        onPlayClip={onPlayClip}
        onReplayLine={() => {}}
        onToggleQuietMode={() => {}}
        onWalkAway={() => {}}
        onSelectListeningOption={() => {}}
        onSelectQuietBubble={() => {}}
        onConfirmWrongItem={() => {}}
        onRetrySpeaking={() => {}}
        onSubmitSpeech={() => Promise.resolve()}
        onFamilyHouseChoice={() => {}}
        onUseHeldItem={() => {}}
        onSleepAtBedtime={() => {}}
        onReturnToMap={() => {}}
      />,
    );

    const serenoButton2 = await screen.findByRole('button', { name: 'sereno' });
    fireEvent.click(serenoButton2);
    const replayBtn = await screen.findByRole('button', {
      name: TOWN_WORDING.wordBubbleReplaySemantic,
    });
    fireEvent.click(replayBtn);
    expect(env.host.phoneVoice.calls.map((entry) => entry.text)).toContain('sereno');
  });

  it('progresses Quest 0 through Quest 3 water handoff with real rendered targets, surfaces Abuela on Day 1 without engine snapshot emission, and never marks speech misses right', async () => {
    const pack = await loadActiveSpanishTownPack();
    const kidSave = makeKidTownSave({
      currentBuildingId: 'family_house',
      currentRoomId: 'family_house_front',
    });
    const env = createTownTestEnv({ pack, initialSave: kidSave });
    const wrapped = new WrappedAppTownEngine(env.townEngine, kidSave);

    const services = { ...env.services, townEngine: wrapped };
    renderWithCoqui(services, <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />);

    // Step 1 (q0SayMami): tap Mami, then submit wrong speech "zapato" -> must NOT show "right" feedback!
    tapRoomTarget(/Talk to Mami/i);
    await waitFor(() => {
      expect(screen.getByTestId('town-mic-wrap')).toBeInTheDocument();
    });
    env.host.speechListener.outcomes.push({
      alternatives: ['zapato'],
      error: null,
      msToSound: 120,
      confidence: 0.99,
    });
    const initialMicWrap = screen.getByTestId('town-mic-wrap');
    fireEvent.click(within(initialMicWrap).getByRole('button', { name: /Microphone/i }));
    await waitFor(() => {
      const liveMicWrap = screen.getByTestId('town-mic-wrap');
      const micBtn = liveMicWrap.querySelector<HTMLButtonElement>('[data-state]');
      expect(micBtn?.dataset['state']).toBe('notYet');
    });
    expect(screen.getByTestId('town-mic-wrap').querySelector('[data-state="right"]')).toBeNull();

    // Wait for the 900ms notYet feedback to clear back to ready, then submit correct speech "Mami" -> advances to q1TapDoor
    await waitFor(
      () => {
        const liveMicWrap = screen.getByTestId('town-mic-wrap');
        const micBtn = liveMicWrap.querySelector<HTMLButtonElement>('[data-state]');
        expect(micBtn?.dataset['state']).toBe('ready');
      },
      { timeout: 2500 },
    );
    env.host.speechListener.outcomes.push({
      alternatives: ['mami'],
      error: null,
      msToSound: 120,
      confidence: 0.98,
    });
    const retryMicBtn = within(screen.getByTestId('town-mic-wrap')).getByRole('button', {
      name: /Microphone/i,
    });
    fireEvent.click(retryMicBtn);
    await waitFor(() => {
      expect(readHouseScript(wrapped)['step']).toBe('q1TapDoor');
    });

    // Step 2 (q1TapDoor): tap door via real doorway target -> advances to q1TapWindow
    const stage = env.host.townStageFactory.creations[0]?.stage;
    stage?.emitTap({ kind: 'doorway', id: 'door_to_living' }, { x: 1, y: 1 });
    await waitFor(() => {
      expect(readHouseScript(wrapped)['step']).toBe('q1TapWindow');
    });

    // Step 3 (q1TapWindow): tap real rendered window touchArea (ta_fh_front_window) -> advances to q1MeetAbuela & surfaces Abuela on Day 1!
    stage?.emitTap({ kind: 'item', id: 'ta_fh_front_window' }, { x: 2, y: 1 });
    await waitFor(() => {
      expect(readHouseScript(wrapped)['step']).toBe('q1MeetAbuela');
      expect(readHouseScript(wrapped)['abuelaAt']).toBe('at_window');
    });
    // Abuela MUST now appear in the stage snapshot at abuela_window_a1 AND in accessible room HUD even though WrappedAppTownEngine emitted no snapshot!
    const abuelaActor = stage?.snapshot.actors.find((actor) => actor.id === 'abuela');
    expect(abuelaActor).toBeDefined();
    // Her porch place beside the window, not the pack's spot behind the shutters.
    const windowPlace = familyHouseStandPoint('family_house_front', 'abuela_window_a1');
    expect(windowPlace).not.toBeNull();
    expect(abuelaActor?.position).toEqual(windowPlace);
    expect(windowPlace).not.toEqual(pack.rooms['family_house_front']?.spots['abuela_window_a1']);
    const roomTargets = openRoomTargets();
    const abuelaBtn = await within(roomTargets).findByRole('button', { name: /Talk to Abuela/i });

    // Step 4 (q1MeetAbuela -> q1TapWindowAgain -> q2HowAreYou -> q2OpenDoor -> q2CloseDoor -> q3PickWater1 -> q3GiveAbuela1 -> q3PickWater2)
    fireEvent.click(abuelaBtn);
    await waitFor(() => {
      expect(readHouseScript(wrapped)['step']).toBe('q1TapWindowAgain');
    });

    stage?.emitTap({ kind: 'item', id: 'ta_fh_front_window' }, { x: 2, y: 1 });
    await waitFor(() => {
      expect(readHouseScript(wrapped)['step']).toBe('q2OpenDoor');
    });

    stage?.emitTap({ kind: 'doorway', id: 'door_to_living' }, { x: 1, y: 1 });
    await waitFor(() => {
      expect(readHouseScript(wrapped)['step']).toBe('q2CloseDoor');
    });

    stage?.emitTap({ kind: 'doorway', id: 'door_to_living' }, { x: 1, y: 1 });
    await waitFor(() => {
      expect(readHouseScript(wrapped)['step']).toBe('q3PickWater1');
    });

    // Tap real rendered water target (ta_fh_front_water), then tap Abuela -> completes first water handoff!
    stage?.emitTap({ kind: 'item', id: 'ta_fh_front_water' }, { x: 2, y: 2 });
    await waitFor(() => {
      expect(readHouseScript(wrapped)['step']).toBe('q3GiveAbuela1');
      expect(readHouseScript(wrapped)['heldItemId']).toBe('item_water');
    });

    tapRoomTarget(/Talk to Abuela/i);
    await waitFor(() => {
      expect(readHouseScript(wrapped)['step']).toBe('q3PickWater2');
    });
  });

  it('schedules both task-help timeouts (q1TapDoor -> q01_1_h1) and short settle timeouts (q12SofiaPlays -> q12Goodbye)', async () => {
    const pack = await loadActiveSpanishTownPack();
    const helpSave = makeKidTownSave({
      currentBuildingId: 'family_house',
      currentRoomId: 'family_house_front',
      worldFlags: {
        characterCreated: true,
        lifeStage: 'a1_kid',
        movedOut: false,
        a1Stage: 'a1_1',
        'quest.family_house': {
          questNumber: 1,
          scriptState: { scriptVersion: 4, step: 'q1TapDoor', headlessPhase: 'task', headlessBeats: [] },
        },
      },
    });
    const env = createTownTestEnv({ pack, initialSave: helpSave });
    const wrapped = new WrappedAppTownEngine(env.townEngine, helpSave);

    vi.useFakeTimers();
    try {
      const first = renderWithCoqui(
        { ...env.services, townEngine: wrapped },
        <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
      );
      await act(async () => {
        vi.advanceTimersByTime(12_000);
        await Promise.resolve();
      });
      expect(readHouseScript(wrapped)['helpShown']).toBe(true);
      first.unmount();

      const settleSave = makeKidTownSave({
        currentBuildingId: 'family_house',
        currentRoomId: 'family_house_patio',
        worldFlags: {
          characterCreated: true,
          lifeStage: 'a1_kid',
          movedOut: false,
          a1Stage: 'a1_1',
          'quest.family_house': {
            questNumber: 12,
            scriptState: {
              scriptVersion: 4,
              step: 'q12SofiaPlays',
              headlessPhase: 'settle',
              headlessBeats: [],
            },
          },
        },
      });
      const settleEnv = createTownTestEnv({ pack, initialSave: settleSave });
      const wrappedSettle = new WrappedAppTownEngine(settleEnv.townEngine, settleSave);
      renderWithCoqui(
        { ...settleEnv.services, townEngine: wrappedSettle },
        <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
      );
      await act(async () => {
        vi.advanceTimersByTime(1500);
        await Promise.resolve();
      });
      expect(readHouseScript(wrappedSettle)['step']).toBe('q12Goodbye');
    } finally {
      vi.useRealTimers();
    }
  });

  it('hides dead Review button on wrapped engines without startA1DuePrompt and for mouth-only due words in quiet mode, and restores canonical quest_house_XX IDs on legacy saves', async () => {
    const pack = await loadActiveSpanishTownPack();
    const waterItem = pack.items['item_water'];
    expect(waterItem).toBeDefined();
    const waterKey = waterItem !== undefined ? townItemProgressKey(waterItem) : 'agua';

    // 1. Wrapped engine without startA1DuePrompt + due ear word -> NO dead Review button
    const legacyQuestSave = makeKidTownSave({
      currentBuildingId: 'family_house',
      currentRoomId: 'family_house_front',
      worldFlags: {
        characterCreated: true,
        lifeStage: 'a1_kid',
        movedOut: false,
        a1Stage: 'a1_1',
        'quest.family_house': {
          questNumber: 9,
          scriptState: { scriptVersion: 4, step: 'q9HungryChoice' },
        },
      },
    });
    const env = createTownTestEnv({
      pack,
      initialSave: legacyQuestSave,
      seedProgress: (progress) => {
        progress.markMet(waterKey);
        progress.answer(waterKey, 'ear', { ok: false, intro: false });
      },
    });
    env.host.clock.advance(2 * 86_400_000);
    const wrapped = new WrappedAppTownEngine(env.townEngine, legacyQuestSave);
    const first = renderWithCoqui(
      { ...env.services, townEngine: wrapped },
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    expect(
      screen.queryByRole('button', { name: TOWN_WORDING.a1DueReviewSemantic() }),
    ).not.toBeInTheDocument();

    // Verify canonical quest_house_00..quest_house_08 IDs show Done in Quest Sheet!
    fireEvent.click(screen.getByRole('button', { name: /^Goal:/i }));
    const doneBadges = await screen.findAllByText(TOWN_WORDING.questCardDoneLabel);
    expect(doneBadges.length).toBe(9);
    first.unmount();

    // 2. Native engine in quiet mode with mouth-only due word -> NO dead Review button
    const mouthOnlyEnv = createTownTestEnv({
      pack,
      initialSave: makeKidTownSave(),
      seedProgress: (progress) => {
        progress.markMet(waterKey);
        progress.answer(waterKey, 'ear', { ok: true });
        progress.answer(waterKey, 'mouth', { ok: true });
      },
    });
    const mouthDueAt = mouthOnlyEnv.progressStore.word(waterKey)?.mouth.due ?? 0;
    expect(mouthDueAt).toBeGreaterThan(0);
    // Advance to mouthDueAt and pass ear there so ONLY mouth is due.
    mouthOnlyEnv.host.clock.set(mouthDueAt + 1000);
    mouthOnlyEnv.progressStore.answer(waterKey, 'ear', { ok: true });
    mouthOnlyEnv.townEngine.dispatch({ type: 'setQuietMode', enabled: true });
    expect(mouthOnlyEnv.progressStore.due('ear', mouthOnlyEnv.host.clock.nowMs())).toEqual([]);
    expect(mouthOnlyEnv.progressStore.due('mouth', mouthOnlyEnv.host.clock.nowMs())).toContain(
      waterKey,
    );
    renderWithCoqui(
      mouthOnlyEnv.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    expect(
      screen.queryByRole('button', { name: TOWN_WORDING.a1DueReviewSemantic() }),
    ).not.toBeInTheDocument();
  });

  it('never marks a second speech miss on a later speaking step (q1MeetAbuela) as right on either native or wrapped engine', async () => {
    const pack = await loadActiveSpanishTownPack();
    const slot = pack.houseTurns != null ? slotForStep(pack.houseTurns, 'q1MeetAbuela') : null;
    expect(slot).not.toBeNull();
    const coreItemIds = slot?.options.map((option) => option.coreItemId) ?? [];

    const makeLap2Save = () =>
      makeKidTownSave({
        currentBuildingId: 'family_house',
        currentRoomId: 'family_house_front',
        worldFlags: {
          characterCreated: true,
          lifeStage: 'a1_kid',
          movedOut: false,
          a1Stage: 'a1_1',
          'quest.family_house': {
            questNumber: 1,
            scriptState: {
              scriptVersion: 4,
              step: 'q1MeetAbuela',
              headlessPhase: 'turn',
              headlessBeats: [],
              firstHouseVisitDone: true,
              lapPlan: slot !== null ? [slot.id] : [],
              abuelaAt: 'at_window',
            },
          },
        },
      });

    const seedOpenForSpeaking = (progress: ReturnType<typeof createTownTestEnv>['progressStore']) => {
      for (const itemId of coreItemIds) {
        const item = pack.items[itemId];
        if (item === undefined) continue;
        const key = townItemProgressKey(item);
        progress.markMet(key);
        progress.answer(key, 'ear', { ok: true });
        progress.answer(key, 'ear', { ok: true });
        progress.answer(key, 'mouth', { ok: true });
      }
    };

    // 1. Native TownWorldEngine: first wrong speech and second wrong speech both report NOT accepted!
    const nativeSave = makeLap2Save();
    const nativeEnv = createTownTestEnv({
      pack,
      initialSave: nativeSave,
      withFamilyHouse: true,
      seedProgress: seedOpenForSpeaking,
    });
    const wrongResult = {
      alternatives: ['zapato'],
      error: null,
      msToSound: 100,
      confidence: 0.99,
    };
    const firstBefore = nativeEnv.townEngine.exportSave();
    const firstView = nativeEnv.townEngine.familyHouse;
    expect(firstView?.canSpeak).toBe(true);
    if (firstView !== null) {
      expect(
        nativeEnv.townEngine.dispatchFamilyHouse(firstView.cue, {
          kind: 'speech',
          result: wrongResult,
        }),
      ).toBe(true);
    }
    expect(
      wasFamilyHouseSpeechAccepted(
        pack,
        'q1MeetAbuela',
        firstBefore,
        nativeEnv.townEngine.exportSave(),
      ),
    ).toBe(false);

    // Drain any retry beat so the second attempt can run
    while (nativeEnv.townEngine.familyHouse?.playback != null) {
      const view = nativeEnv.townEngine.familyHouse;
      const pb = view.playback;
      if (pb === null) break;
      nativeEnv.townEngine.dispatchFamilyHouse(view.cue, {
        kind: 'played',
        lineKey: pb.lineKey,
        clipId: pb.clipId,
      });
    }
    const secondBefore = nativeEnv.townEngine.exportSave();
    const secondView = nativeEnv.townEngine.familyHouse;
    expect(secondView?.canSpeak).toBe(true);
    if (secondView !== null) {
      expect(
        nativeEnv.townEngine.dispatchFamilyHouse(secondView.cue, {
          kind: 'speech',
          result: wrongResult,
        }),
      ).toBe(true);
    }
    expect(
      wasFamilyHouseSpeechAccepted(
        pack,
        'q1MeetAbuela',
        secondBefore,
        nativeEnv.townEngine.exportSave(),
      ),
    ).toBe(false);

    // 2. WrappedAppTownEngine + LocalFamilyHouseRunner:
    //    - Correct "mami" at q0SayMami (where reducer returns spoken=null) reports accepted = true!
    const mamiSave = makeKidTownSave({
      currentBuildingId: 'family_house',
      currentRoomId: 'family_house_front',
      worldFlags: {
        characterCreated: true,
        lifeStage: 'a1_kid',
        movedOut: false,
        a1Stage: 'a1_1',
        'quest.family_house': {
          questNumber: 0,
          scriptState: {
            scriptVersion: 4,
            step: 'q0SayMami',
            headlessPhase: 'turn',
            headlessBeats: [],
          },
        },
      },
    });
    const mamiEnv = createTownTestEnv({ pack, initialSave: mamiSave });
    const wrappedMami = new WrappedAppTownEngine(mamiEnv.townEngine, mamiSave);
    const mamiRunner = new LocalFamilyHouseRunner();
    const mamiDeps = {
      engine: wrappedMami,
      pack,
      progress: mamiEnv.progressStore,
      store: mamiEnv.townSpaceStore,
      clock: mamiEnv.host.clock,
      rng: mamiEnv.services.rng,
    };
    const mamiBefore = wrappedMami.exportSave();
    const mamiView = mamiRunner.view(mamiDeps);
    expect(mamiView?.canSpeak).toBe(true);
    if (mamiView !== null) {
      expect(
        mamiRunner.apply(mamiDeps, mamiView.cue, {
          kind: 'speech',
          result: { alternatives: ['mami'], error: null, msToSound: 100, confidence: 0.98 },
        }),
      ).toBe(true);
    }
    expect(
      wasFamilyHouseSpeechAccepted(pack, 'q0SayMami', mamiBefore, wrappedMami.exportSave()),
    ).toBe(true);

    //    - 1st and 2nd wrong speech on q1MeetAbuela both report accepted = false!
    const wrappedSave = makeLap2Save();
    const wrappedEnv = createTownTestEnv({
      pack,
      initialSave: wrappedSave,
      seedProgress: seedOpenForSpeaking,
    });
    const wrapped = new WrappedAppTownEngine(wrappedEnv.townEngine, wrappedSave);
    const runner = new LocalFamilyHouseRunner();
    const deps = {
      engine: wrapped,
      pack,
      progress: wrappedEnv.progressStore,
      store: wrappedEnv.townSpaceStore,
      clock: wrappedEnv.host.clock,
      rng: wrappedEnv.services.rng,
    };
    const w1Before = wrapped.exportSave();
    const w1 = runner.view(deps);
    expect(w1?.canSpeak).toBe(true);
    if (w1 !== null) {
      expect(runner.apply(deps, w1.cue, { kind: 'speech', result: wrongResult })).toBe(true);
    }
    expect(
      wasFamilyHouseSpeechAccepted(pack, 'q1MeetAbuela', w1Before, wrapped.exportSave()),
    ).toBe(false);
    while (runner.view(deps)?.playback != null) {
      const view = runner.view(deps);
      if (view === null || view.playback === null) break;
      runner.apply(deps, view.cue, {
        kind: 'played',
        lineKey: view.playback.lineKey,
        clipId: view.playback.clipId,
      });
    }
    const w2Before = wrapped.exportSave();
    const w2 = runner.view(deps);
    expect(w2?.canSpeak).toBe(true);
    if (w2 !== null) {
      expect(runner.apply(deps, w2.cue, { kind: 'speech', result: wrongResult })).toBe(true);
    }
    expect(
      wasFamilyHouseSpeechAccepted(pack, 'q1MeetAbuela', w2Before, wrapped.exportSave()),
    ).toBe(false);
  });

  it('walks multi-hop Family House room switcher paths (q12GoPatio front -> patio) through door inputs so q12Draw and q12MeetSofia advance on native and wrapped engines', async () => {
    const pack = await loadActiveSpanishTownPack();
    const makeQ12Save = () =>
      makeKidTownSave({
        currentBuildingId: 'family_house',
        currentRoomId: 'family_house_front',
        worldFlags: {
          characterCreated: true,
          lifeStage: 'a1_kid',
          movedOut: false,
          a1Stage: 'a1_1',
          'quest.family_house': {
            questNumber: 12,
            heldItemId: 'item_water',
            scriptState: {
              scriptVersion: 4,
              step: 'q12GoPatio',
              heldItemId: 'item_water',
              headlessPhase: 'task',
              headlessBeats: [],
            },
          },
        },
      });

    // 1. Native TownWorldEngine with Family House enabled
    const nativeSave = makeQ12Save();
    const nativeEnv = createTownTestEnv({
      pack,
      initialSave: nativeSave,
      withFamilyHouse: true,
    });
    const first = renderWithCoqui(
      nativeEnv.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    fireEvent.click(screen.getByRole('button', { name: /House map/i }));
    const patioBtnNative = await screen.findByRole('button', { name: /^Walk to .*Patio/i });
    fireEvent.click(patioBtnNative);
    await waitFor(() => {
      expect(nativeEnv.townEngine.state.currentRoomId).toBe('family_house_patio');
      expect(nativeEnv.townEngine.familyHouse?.step).toBe('q12MeetSofia');
    });
    const nativeScript = readHouseScript(nativeEnv.townEngine);
    expect(HOUSE_DRAWS).toContain(nativeScript['q12Draw']);
    first.unmount();

    // 2. WrappedAppTownEngine (LocalFamilyHouseRunner fallback)
    const wrappedSave = makeQ12Save();
    const wrappedEnv = createTownTestEnv({ pack, initialSave: wrappedSave });
    const wrapped = new WrappedAppTownEngine(wrappedEnv.townEngine, wrappedSave);
    renderWithCoqui(
      { ...wrappedEnv.services, townEngine: wrapped },
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    fireEvent.click(screen.getByRole('button', { name: /House map/i }));
    const patioBtnWrapped = await screen.findByRole('button', { name: /^Walk to .*Patio/i });
    fireEvent.click(patioBtnWrapped);
    await waitFor(() => {
      expect(wrapped.state.currentRoomId).toBe('family_house_patio');
      expect(readHouseScript(wrapped)['step']).toBe('q12MeetSofia');
    });
    expect(HOUSE_DRAWS).toContain(readHouseScript(wrapped)['q12Draw']);
  });

  for (const mode of ['floor', 'interactive'] as const satisfies readonly PorchMode[]) {
  it(`[${mode}] binds the porch targets to their real props (one unpositioned item each, no stand-in boxes), walks direct 3D doorway taps to authored walkTo approach points, and hides Review when only a non-Town word is due`, async () => {
    porchMode.value = mode;
    const pack = await loadActiveSpanishTownPack();
    const kidSave = makeKidTownSave({
      currentBuildingId: 'family_house',
      currentRoomId: 'family_house_front',
    });
    const env = createTownTestEnv({
      pack,
      initialSave: kidSave,
      withFamilyHouse: true,
      seedProgress: (progress) => {
        // Non-Town word due in shared progress store — NOT an unlocked A1 Town item.
        progress.markMet('sereno');
        progress.answer('sereno', 'ear', { ok: true });
      },
    });
    env.host.clock.advance(2 * 86_400_000);
    expect(env.progressStore.due('ear', env.host.clock.nowMs())).toContain('sereno');

    renderWithCoqui(env.services, <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />);

    // 1. Non-Town due word must NOT surface a dead Review button on native A1 engine
    expect(
      screen.queryByRole('button', { name: TOWN_WORDING.a1DueReviewSemantic() }),
    ).not.toBeInTheDocument();

    // 2. The four porch targets are the real props: no positioned stand-in item (which the stage
    // would draw as a white box), and exactly one unpositioned item per bound prop, under the id
    // the scene gives it (`touchAreaId ?? id`), whichever way the scene is authored.
    const stage = env.host.townStageFactory.creations[0]?.stage;
    expect(stage).toBeDefined();
    const bound = boundStageIds();
    expect(new Set(bound.map((entry) => entry.stageId)).size).toBe(
      FAMILY_HOUSE_FRONT_PORCH_BINDINGS.length,
    );
    for (const entry of bound) {
      expect(
        stage?.snapshot.items.find((item) => item.id === entry.bindingId),
        `${entry.bindingId} must not be a stage item`,
      ).toBeUndefined();
      const matches = stage?.snapshot.items.filter((item) => item.id === entry.stageId) ?? [];
      expect(matches, `one stage item for ${entry.stageId}`).toHaveLength(1);
      expect(matches[0]?.position).toBeNull();
      expect(entry.interactive).toBe(mode === 'interactive');
      expect(entry.touchAreaId !== null).toBe(mode === 'interactive');
    }

    // 3. Direct 3D doorway tap walks to the authored doorway.walkTo approach point (not the raw raycast point)
    await act(async () => {
      await Promise.resolve();
    });
    const frontScene = getTownScene('family_house_front');
    const doorToLiving = frontScene?.doorways.find((d) => d.id === 'door_to_living');
    expect(frontScene).not.toBeNull();
    expect(doorToLiving).toBeDefined();
    if (frontScene !== null && doorToLiving !== undefined) {
      const expectedWalkTo = worldPointToLayout(frontScene.floorSpace, doorToLiving.walkTo);
      act(() => {
        stage?.emitTap({ kind: 'doorway', id: 'door_to_living' }, { x: 0.99, y: 0.99 });
      });
      const walkCmd = [...(stage?.commands ?? [])]
        .reverse()
        .find((cmd) => cmd.type === 'walkTo');
      expect(walkCmd).toBeDefined();
      if (walkCmd?.type === 'walkTo') {
        expect(walkCmd.to.x).toBeCloseTo(expectedWalkTo.x, 4);
        expect(walkCmd.to.y).toBeCloseTo(expectedWalkTo.y, 4);
      }
    }
  });
  }

  for (const mode of ['floor', 'interactive'] as const satisfies readonly PorchMode[]) {
    it(`[${mode}] acts on the porch props themselves and the targets sheet still lists them`, async () => {
      porchMode.value = mode;
      const pack = await loadActiveSpanishTownPack();
      const save = makeKidTownSave({
        currentBuildingId: 'family_house',
        currentRoomId: 'family_house_front',
        worldFlags: {
          characterCreated: true,
          lifeStage: 'a1_kid',
          movedOut: false,
          a1Stage: 'a1_1',
          'quest.family_house': {
            questNumber: 5,
            heldItemId: 'item_water',
            scriptState: {
              scriptVersion: 4,
              step: 'q5WaterBig',
              headlessPhase: 'task',
              headlessBeats: [],
              heldItemId: 'item_water',
            },
          },
        },
      });
      const env = createTownTestEnv({ pack, initialSave: save });
      const wrapped = new WrappedAppTownEngine(env.townEngine, save);
      renderWithCoqui(
        { ...env.services, townEngine: wrapped },
        <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
      );
      await act(async () => {
        await Promise.resolve();
      });
      const stage = env.host.townStageFactory.creations[0]?.stage;
      expect(stage).toBeDefined();
      const scene = getTownScene('family_house_front');
      expect(scene).not.toBeNull();
      if (scene === null) return;
      const bound = boundStageIds();
      const bigPlanter = bound.find((entry) => entry.bindingId === 'plant_big_planter');
      const smallPlanter = bound.find((entry) => entry.bindingId === 'plant_small_pot_1');
      expect(bigPlanter).toBeDefined();
      expect(smallPlanter).toBeDefined();
      if (bigPlanter === undefined || smallPlanter === undefined) return;
      const walks = () => stage?.commands.filter((cmd) => cmd.type === 'walkTo').length ?? 0;

      // The accessible targets sheet still lists the four porch targets.
      const sheet = openRoomTargets();
      expect(within(sheet).getAllByRole('button', { name: /^Tap / }).length).toBeGreaterThanOrEqual(4);
      fireEvent.click(within(sheet).getByRole('button', { name: TOWN_WORDING.closeLabel }));

      // q5WaterBig: tapping the big planter's real prop waters it, and only it glows.
      expect(readHouseScript(wrapped)['step']).toBe('q5WaterBig');
      expect(
        stage?.snapshot.items.filter((item) => item.state === 'highlighted').map((item) => item.id),
      ).toEqual([bigPlanter.stageId]);
      act(() => {
        stage?.emitTap({ kind: 'item', id: bigPlanter.stageId }, { x: 0.5, y: 0.5 });
      });
      await waitFor(() => {
        expect(readHouseScript(wrapped)['step']).toBe('q5TapSmall');
      });

      // q5TapSmall: the small planter is asked for. A floor tap on its footprint is the interim path
      // (only while the scene's prop is not interactive): the child walks to the planter and then
      // acts. Once the prop is interactive the stage reports the prop itself and the floor tap is
      // just a walk.
      const planter = scene.props.find((prop) => prop.id === smallPlanter.anchorId);
      expect(planter).toBeDefined();
      if (planter === undefined) return;
      const onPlanter = worldPointToLayout(scene.floorSpace, planter.position);
      const walksBefore = walks();
      act(() => {
        stage?.emitTap({ kind: 'point', point: onPlanter }, onPlanter);
      });
      if (mode === 'floor') {
        await waitFor(() => {
          expect(readHouseScript(wrapped)['step']).toBe('q5PickWater2');
        });
        expect(walks(), 'the interim floor tap walks to the planter, then acts').toBe(walksBefore + 1);
      } else {
        expect(walks(), 'a floor tap on an interactive prop is only a walk').toBe(walksBefore + 1);
        expect(readHouseScript(wrapped)['step']).toBe('q5TapSmall');
        act(() => {
          stage?.emitTap({ kind: 'item', id: smallPlanter.stageId }, { x: 0.5, y: 0.5 });
        });
        await waitFor(() => {
          expect(readHouseScript(wrapped)['step']).toBe('q5PickWater2');
        });
      }

      // A floor tap away from every porch prop still walks.
      const before = walks();
      const away = worldPointToLayout(scene.floorSpace, {
        x: planter.position.x + 3,
        z: planter.position.z + 3,
      });
      act(() => {
        stage?.emitTap({ kind: 'point', point: away }, away);
      });
      expect(walks()).toBe(before + 1);
    });
  }
});
