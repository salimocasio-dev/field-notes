import {
  type SpeechResult,
  type SpeechTurn,
  type TownPack,
  type TownSave,
  type TownStageAssetResolver,
  type TownStageTarget,
} from '@coqui/contracts';
import { NocheScreen, useReducedMotion } from '@coqui/ui';
import {
  useClipPlayer,
  useClock,
  useFamilyHouseQuests,
  useHaptics,
  useKeyValueStore,
  usePhoneVoice,
  useProgressStore,
  useRng,
  useSpeechListener,
  useStorageSpace,
  useTownEngine,
  useWordDictionary,
} from '@coqui/wiring';
import {
  FAMILY_HOUSE_GRAPH,
  type A1StageExamHandoff,
  type FamilyHouseInput,
  type FamilyHouseView,
  type HouseChoice,
} from '@coqui/world';
import {
  useCallback,
  useEffect,
  useMemo,
  useRef,
  useState,
  useSyncExternalStore,
} from 'react';
import { CaptionAndTurnDock } from './caption-and-turn.tsx';
import {
  confirmWrongItemOnEngine,
  extraFamilyHouseRoomTargets,
  familyHouseHighlightStageIds,
  readHouseScriptState,
  hasEligibleA1DueReview,
  resolveA1ExamHandoff,
  resolveActiveHomeBuildingId,
  resolveCanMoveOut,
  resolveCompanionNpc,
  resolveFamilyHouseTargetInput,
  resolveIsA1KidMode,
  resolveIsItemUnlocked,
  resolveItemPrice,
  resolveShopCatalogIds,
  retrySpeakingOnEngine,
  shortestFamilyHouseDoorPath,
  worldCapabilitiesOf,
} from './engine-bridge.ts';
import {
  recallHouseLine,
  resolveBeatCaption,
  resolveActiveQuestInfo,
  resolveBeatLine,
  resolveHouseRestingCaption,
  resolveNpcShortName,
  resolveRoomLabel,
  type BeatCaption,
  type HouseLineMemory,
} from './labels.ts';
import { FirstQuestTipBanner, ringTipKey, TownQuestSheet } from './quest-sheet.tsx';
import { hasRoomCues, RoomCues, type RoomCuesProps } from './hud-parts.tsx';
import {
  familyHouseOpenRoomIds,
  familyHouseStageIdsForProp,
  guideActorNpcId,
  heldEmptyGlassSource,
  porchShuttersOpen,
} from './family-house-targets.ts';
import { silentLineHoldMs } from './line-pacing.ts';
import { RoomHud } from './room-hud.tsx';
import { RoomSwitcherDrawer } from './room-switcher.tsx';
import {
  persistQuietMode,
  persistTipsState,
  readTipsState,
  resolveTownStore,
  TOWN_STORAGE_SPACE,
  type FirstQuestTipsState,
} from './save-store.ts';
import { buildTownStageSnapshot, resolveActiveRoomId } from './stage-snapshot.ts';
import { StageView, type StageViewHandle } from './stage-view.tsx';
import type { HouseActionInput, HouseActionStateView } from './house-actions.ts';
import { useCarriedDrink, useCarriedDrinkRestore } from './use-carried-drink.ts';
import { useHouseActionController } from './use-house-action-controller.ts';
import { useFamilyHouseRunner } from './use-family-house-runner.ts';
import { usePageVisible } from './use-page-visible.ts';
import { TOWN_WORDING } from './wording.ts';

/** How long a "not open yet" notice stays, in ms. Long enough to read twice. */
const LOCKED_NOTICE_MS = 5000;

export interface TownRoomScreenProps {
  readonly pack: TownPack;
  readonly packCode: string;
  readonly assets: TownStageAssetResolver;
  readonly active: boolean;
  readonly onOpenMap: () => void;
  readonly onOpenCloset: () => void;
  readonly onStartStageExam: (handoff: A1StageExamHandoff) => void;
  readonly onStartGrowUp: () => void;
  /**
   * Where the story line on the caption is kept while this screen is away (the town map, the
   * closet). Whoever shows the room and those screens by turns owns the box; the room writes the
   * line it shows into it and reads it back when it is shown again. Without it the room looks the
   * step's line up afresh every time.
   */
  readonly lineMemory?: { current: HouseLineMemory | null } | undefined;
}

// Reads the engine save whenever the house revision ticks (feature-only writes emit no snapshot).
function readSaveAtRevision(engine: ReturnType<typeof useTownEngine>, revision: number): TownSave {
  if (!Number.isFinite(revision)) throw new RangeError('Invalid house revision');
  return engine.exportSave();
}

export function TownRoomScreen({
  pack,
  packCode,
  assets,
  active,
  onOpenMap,
  onOpenCloset,
  onStartStageExam,
  onStartGrowUp,
  lineMemory,
}: TownRoomScreenProps) {
  const engine = useTownEngine();
  const caps = worldCapabilitiesOf(engine);
  const progress = useProgressStore();
  const clipPlayer = useClipPlayer();
  const speechListener = useSpeechListener();
  const phoneVoice = usePhoneVoice();
  const dictionary = useWordDictionary();
  const clock = useClock();
  const rng = useRng();
  const familyHouseQuests = useFamilyHouseQuests();
  const haptics = useHaptics();
  const fallbackStore = useKeyValueStore();
  const scopedStorage = useStorageSpace(TOWN_STORAGE_SPACE);
  const townStore = useMemo(
    () => resolveTownStore(scopedStorage, fallbackStore, packCode),
    [scopedStorage, fallbackStore, packCode],
  );
  const reducedMotion = useReducedMotion();
  const pageVisible = usePageVisible();
  // Nothing advances while another tab is shown or the page is in the background.
  const running = active && pageVisible;

  const snapshot = useSyncExternalStore(
    useCallback((cb: () => void) => engine.changes.subscribe(cb), [engine]),
    useCallback(() => engine.state, [engine]),
  );

  // Track a monotonic progress revision so derived A1 due / graduation cues never go stale.
  const progressRevisionRef = useRef(0);
  const progressRevision = useSyncExternalStore(
    useCallback(
      (cb: () => void) =>
        progress.changes.subscribe(() => {
          progressRevisionRef.current += 1;
          cb();
        }),
      [progress],
    ),
    () => progressRevisionRef.current,
  );

  const a1Done = useMemo(() => {
    if (progressRevision < 0) return false;
    if ('a1Done' in progress && typeof progress.a1Done === 'boolean') {
      return progress.a1Done;
    }
    return progress.levelResult?.['a1Done'] === true;
  }, [progress, progressRevision]);

  const [tipsState, setTipsState] = useState<FirstQuestTipsState>(() => readTipsState(townStore));
  const [questSheetOpen, setQuestSheetOpen] = useState(false);
  const [roomSwitcherOpen, setRoomSwitcherOpen] = useState(false);
  const [itemsDrawerOpen, setItemsDrawerOpen] = useState(false);
  const [roomTargetsOpen, setRoomTargetsOpen] = useState(false);
  const [shopFeedback, setShopFeedback] = useState<string | null>(null);
  const [lockedNotice, setLockedNotice] = useState<string | null>(null);
  // A word's meaning is open over the line: the tip steps aside so the two never share the spot.
  const [wordMeaningOpen, setWordMeaningOpen] = useState(false);
  const [speechUnavailableMessage, setSpeechUnavailableMessage] = useState<string | null>(null);
  const [micFeedbackState, setMicFeedbackState] = useState<'right' | 'notYet' | null>(null);
  const [isListeningSpeech, setIsListeningSpeech] = useState(false);
  /** A mic press is being handled: from the tap, through the device check and capture, to the answer. */
  const [micBusy, setMicBusy] = useState(false);
  const [captionOverride, setCaptionOverride] = useState<{
    readonly text: string;
    readonly speakerId: string | null;
    readonly clipId: string | null;
  } | null>(null);

  const stageHandleRef = useRef<StageViewHandle>(null);
  const micTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const activeSpeechTurnRef = useRef<SpeechTurn | null>(null);
  /** Counts speech attempts that no longer count: bumped on pause and unmount so a late mic check bails. */
  const speechAttemptRef = useRef(0);
  const runningRef = useRef(running);
  runningRef.current = running;

  useEffect(() => {
    return () => {
      speechAttemptRef.current += 1;
      if (micTimerRef.current !== null) clearTimeout(micTimerRef.current);
      const pendingTurn = activeSpeechTurnRef.current;
      activeSpeechTurnRef.current = null;
      if (pendingTurn !== null) {
        try {
          pendingTurn.cancel();
        } catch {
          // Ignore cancellation failures during unmount.
        }
      }
    };
  }, []);

  // Going inactive stops the sound and any open mic turn; coming back replays the current line.
  useEffect(() => {
    if (running) return;
    speechAttemptRef.current += 1;
    void clipPlayer.stop().catch(() => {});
    void phoneVoice.stop().catch(() => {});
    if (micTimerRef.current !== null) {
      clearTimeout(micTimerRef.current);
      micTimerRef.current = null;
    }
    setMicFeedbackState(null);
    const pendingTurn = activeSpeechTurnRef.current;
    activeSpeechTurnRef.current = null;
    if (pendingTurn !== null) {
      setIsListeningSpeech(false);
      try {
        pendingTurn.cancel();
      } catch {
        // Ignore cancellation failures while pausing.
      }
    }
  }, [running, clipPlayer, phoneVoice]);

  // Ticks when the mic check below changes what the house may ask for: the engine swaps its cue
  // without a change event, so the view is read again.
  const [houseSpeechRevision, setHouseSpeechRevision] = useState(0);
  // The engine's own house is used only while it is playing it (today's app); otherwise the
  // unified Quest Factory runner plays it. Request: coqui/requests/1863-next-feature-town-needs-next-app-feature-hosted-family-house.md
  const house = useFamilyHouseRunner({
    engine,
    pack,
    progress,
    store: townStore,
    clock,
    rng,
    quests: familyHouseQuests,
    snapshot,
    speechRevision: houseSpeechRevision,
  });
  const familyHouse = house.view;
  // The unified runner plays the house (not an engine with a house of its own): its doors are open.
  const unifiedHouse = house.walkTo !== null;
  const saved: TownSave = useMemo(
    () => readSaveAtRevision(engine, house.revision),
    [engine, snapshot, house.revision],
  );
  const worldFlags = saved.worldFlags;

  const activeRoomId = resolveActiveRoomId(pack, snapshot);
  const roomLayout = activeRoomId !== null ? pack.rooms[activeRoomId] : undefined;

  // The story line last on the caption. It outlives the caption's own state: a trip to the town
  // map takes this screen down, so the line is kept in `lineMemory` with the room and step it
  // stands at, and read back when the screen is up again at that same room and step. Left at
  // another step, it is dropped: the story moved on.
  const houseStep = familyHouse?.step ?? null;
  const [houseLine, setHouseLine] = useState<BeatCaption | null>(() =>
    recallHouseLine(lineMemory?.current, activeRoomId, houseStep),
  );
  useEffect(() => {
    if (lineMemory === undefined || houseStep === null) return;
    lineMemory.current =
      houseLine === null ? null : { roomId: activeRoomId, step: houseStep, line: houseLine };
  }, [activeRoomId, houseLine, houseStep, lineMemory]);

  // The drink the learner carries: in the hand on the stage, or still on the table (never neither).
  // Which of the house's two empty glasses it is, when it is one, is in the save.
  const carried = useCarriedDrink(
    activeRoomId,
    familyHouse?.heldPropId ?? null,
    heldEmptyGlassSource(readHouseScriptState(worldFlags)),
  );

  const {
    recordAcceptedTransition,
    cancelAll: cancelHouseActions,
    handleActionEvent,
    isFollowUpGated,
    activeActionItemIds,
    transientVesselIds,
    restoreCarriedDrink,
    hasPendingHandTransfer,
    handTransfersSettled,
  } = useHouseActionController({
    stageHandleRef,
    activeRoomId,
    running,
    onTakenInHand: carried.onTakenInHand,
    onHandTransferCutShort: carried.onHandTransferCutShort,
  });

  const {
    readView: readHouseView,
    script: readHouseScript,
    dispatch: dispatchHouse,
    sleep: sleepHouse,
  } = house;
  const readHouseActionSnapshot = useCallback((): {
    readonly stateView: HouseActionStateView;
    readonly view: FamilyHouseView;
    readonly worldFlags: TownSave['worldFlags'];
  } | null => {
    const view = readHouseView();
    if (view === null) return null;
    const currentSave = engine.exportSave();
    const script = readHouseScript() ?? readHouseScriptState(currentSave.worldFlags);
    return {
      view,
      worldFlags: currentSave.worldFlags,
      stateView: {
        step: view.step,
        phase: typeof script['headlessPhase'] === 'string' ? script['headlessPhase'] : 'task',
        roomId: view.room,
        heldItemId: view.heldItemId,
        heldPropId: view.heldPropId,
        script,
      },
    };
  }, [engine, readHouseView, readHouseScript]);

  const notifyHouseActionTransition = useCallback(
    (before: HouseActionStateView | null, input: HouseActionInput): void => {
      if (before === null) return;
      const afterSnapshot = readHouseActionSnapshot();
      if (afterSnapshot === null) return;
      const postRoomSnapshot = buildTownStageSnapshot({
        pack,
        state: engine.state,
        worldFlags: afterSnapshot.worldFlags,
        playerAt: null,
        reducedMotion,
        familyHouse: afterSnapshot.view,
      });
      const availableActorIds = new Set(postRoomSnapshot.actors.map((actor) => actor.id));
      const availableItemIds = new Set(
        postRoomSnapshot.items
          // The guide over a person is a mark, not a thing an action could pick up or use.
          .filter((item) => item.state !== 'hidden' && guideActorNpcId(item.id) === null)
          .map((item) => item.id),
      );
      recordAcceptedTransition({
        before,
        after: afterSnapshot.stateView,
        input,
        availableActorIds,
        availableItemIds,
      });
    },
    [engine, pack, readHouseActionSnapshot, recordAcceptedTransition, reducedMotion],
  );

  const dispatchFamilyHouseInput = useCallback(
    (cue: object, input: FamilyHouseInput): boolean => {
      const shouldPlanAction =
        (stageHandleRef.current?.actionSupport() ?? null) !== null &&
        input.kind !== 'played' &&
        input.kind !== 'timeout' &&
        input.kind !== 'speechUnavailable' &&
        input.kind !== 'door';
      const before = shouldPlanAction ? (readHouseActionSnapshot()?.stateView ?? null) : null;
      const handled = dispatchHouse(cue, input);
      if (handled && shouldPlanAction) {
        notifyHouseActionTransition(before, input);
      }
      return handled;
    },
    [dispatchHouse, notifyHouseActionTransition, readHouseActionSnapshot],
  );

  const setHouseSpeech = house.setSpeech;
  const setFamilyHouseSpeech = useCallback(
    (available: boolean): void => {
      setHouseSpeech(available);
    },
    [setHouseSpeech],
  );

  // The house starts out assuming no microphone. Ask the device once the house is on screen (a
  // passive check: no permission prompt), so the speaking turns are offered where it can listen.
  const hasFamilyHouse = familyHouse !== null;
  useEffect(() => {
    if (!hasFamilyHouse) return undefined;
    const check = { live: true };
    void (async () => {
      let available: boolean;
      try {
        available = await speechListener.available();
      } catch {
        available = false;
      }
      if (!check.live) return;
      setFamilyHouseSpeech(available);
      setHouseSpeechRevision((revision) => revision + 1);
    })();
    return () => {
      check.live = false;
    };
  }, [hasFamilyHouse, setFamilyHouseSpeech, speechListener]);

  /** The player goes back to a room's entry spot only when the room really changed. */
  const resetPlayerIfRoomChanged = useCallback(
    (beforeRoomId: string | null): void => {
      if (resolveActiveRoomId(pack, engine.state) !== beforeRoomId) {
        stageHandleRef.current?.resetPlayerPosition();
      }
    },
    [engine, pack],
  );

  const commitFamilyHouseBedtime = useCallback(
    (cue: object): void => {
      const shouldPlanAction = (stageHandleRef.current?.actionSupport() ?? null) !== null;
      const before = shouldPlanAction ? (readHouseActionSnapshot()?.stateView ?? null) : null;
      sleepHouse(cue);
      if (shouldPlanAction) {
        notifyHouseActionTransition(before, { kind: 'sleep' });
      }
    },
    [sleepHouse, notifyHouseActionTransition, readHouseActionSnapshot],
  );

  const isA1KidMode = resolveIsA1KidMode(engine, saved, snapshot);
  const activeHomeBuildingId = resolveActiveHomeBuildingId(engine, pack, saved, a1Done);
  const isHome = snapshot.currentBuildingId === activeHomeBuildingId;
  const canOpenCloset = isHome && !isA1KidMode;

  const a1ExamHandoff = useMemo(() => {
    if (progressRevision < 0) return null;
    return resolveA1ExamHandoff(engine, pack, progress, snapshot, saved, a1Done);
  }, [a1Done, engine, pack, progress, progressRevision, saved, snapshot]);

  const canMoveOut = useMemo(() => {
    if (progressRevision < 0) return false;
    return resolveCanMoveOut(engine, progress, snapshot, saved, false);
  }, [engine, progress, progressRevision, saved, snapshot]);

  const highlightedItemIds = useMemo(() => {
    const ids = new Set<string>();
    if (snapshot.activePrompt !== null) {
      for (const option of snapshot.activePrompt.options) {
        if (option.itemId !== null) ids.add(option.itemId);
      }
    }
    if (familyHouse !== null && house.targets !== null) {
      for (const propId of house.targets.propIds) {
        for (const id of familyHouseStageIdsForProp(activeRoomId, propId)) ids.add(id);
      }
    } else if (familyHouse !== null) {
      const script = readHouseScriptState(worldFlags);
      const phase = script['headlessPhase'];
      for (const id of familyHouseHighlightStageIds(
        activeRoomId,
        familyHouse.step,
        typeof phase === 'string' ? phase : 'task',
        familyHouse.heldItemId,
        script,
      )) {
        ids.add(id);
      }
    }
    return ids;
  }, [snapshot.activePrompt, familyHouse, house.targets, worldFlags, activeRoomId]);

  const hiddenItemIds = carried.hiddenItemIds;

  const activeSpeakerId =
    familyHouse?.playback?.speakerId ??
    snapshot.activePrompt?.speakerId ??
    captionOverride?.speakerId ??
    null;

  const stageSnapshot = useMemo(
    () =>
      buildTownStageSnapshot({
        pack,
        state: snapshot,
        worldFlags,
        playerAt: null,
        reducedMotion,
        familyHouse,
        houseTargets: house.targets,
        highlightedItemIds,
        hiddenItemIds,
        activeActionItemIds,
        activeSpeakerId,
      }),
    [
      pack,
      snapshot,
      worldFlags,
      reducedMotion,
      familyHouse,
      house.targets,
      highlightedItemIds,
      hiddenItemIds,
      activeActionItemIds,
      activeSpeakerId,
    ],
  );

  // The porch window: closed until the story opens it on Abuela, and closed on her again.
  const shuttersOpen = useMemo(
    () => porchShuttersOpen(activeRoomId, familyHouse, worldFlags),
    [activeRoomId, familyHouse, worldFlags],
  );

  const isPlayerWalking = useCallback(
    (): boolean => stageHandleRef.current?.isPlayerWalking() ?? false,
    [],
  );
  const carriedDrinkGate = useMemo(
    () => ({ restoreCarriedDrink, hasPendingHandTransfer, handTransfersSettled, isPlayerWalking }),
    [restoreCarriedDrink, hasPendingHandTransfer, handTransfersSettled, isPlayerWalking],
  );
  useCarriedDrinkRestore(carried, activeRoomId, running, stageSnapshot, carriedDrinkGate);

  // Sync Family House beat playback to ClipPlayer + dispatch 'played'.
  // Quiet mode only disables the microphone; audio always plays (docs 28, 32, 34).
  const playbackCue = familyHouse?.cue ?? null;
  const playbackLineKey = familyHouse?.playback?.lineKey ?? null;
  const playbackClipId = familyHouse?.playback?.clipId ?? null;
  const playbackSpeakerId = familyHouse?.playback?.speakerId ?? null;
  const playbackLineText = house.playingLine?.text ?? null;
  // The line that follows drinking plays while the drinking action does; every other waits for it.
  const drinkLineClipId = useMemo(() => resolveBeatCaption(pack, 'q06_3_u1')?.clipId ?? null, [pack]);
  const isDrinkLine =
    playbackLineKey === 'q06_3_u1' || (drinkLineClipId !== null && playbackClipId === drinkLineClipId);
  const blockPlaybackForAction = isFollowUpGated && !isDrinkLine;
  const roomNowRef = useRef(activeRoomId);
  roomNowRef.current = activeRoomId;
  useEffect(() => {
    if (
      !running ||
      blockPlaybackForAction ||
      playbackCue === null ||
      playbackLineKey === null ||
      playbackClipId === null ||
      playbackSpeakerId === null
    ) {
      return undefined;
    }
    let cancelled = false;
    let sounding = false;
    const saidIn = roomNowRef.current;
    let holdTimer: ReturnType<typeof setTimeout> | null = null;
    const shownAtMs = clock.nowMs();
    const lineText =
      playbackLineText ?? resolveBeatLine(pack, playbackLineKey, snapshot.appearance.sex);
    if (lineText !== null) {
      setLockedNotice(null);
      const sameLine = (prev: BeatCaption | null): boolean =>
        prev?.text === lineText &&
        prev.speakerId === playbackSpeakerId &&
        prev.clipId === playbackClipId;
      const line: BeatCaption = {
        text: lineText,
        speakerId: playbackSpeakerId,
        clipId: playbackClipId,
      };
      setCaptionOverride((prev) => (prev !== null && sameLine(prev) ? prev : line));
      setHouseLine((prev) => (sameLine(prev) ? prev : line));
    }
    const finishLine = (): void => {
      if (cancelled) return;
      dispatchFamilyHouseInput(playbackCue, {
        kind: 'played',
        lineKey: playbackLineKey,
        clipId: playbackClipId,
      });
    };
    const finishPlayback = async (): Promise<void> => {
      // The player answers `false` when the recording is missing, would not load, or the sound is
      // off, and may reject. Either way nothing was heard.
      let heard: boolean;
      sounding = true;
      try {
        heard = await clipPlayer.play(playbackClipId);
      } catch {
        heard = false;
      }
      sounding = false;
      if (cancelled) return;
      if (heard) {
        finishLine();
        return;
      }
      // Nothing held the line on screen, so it is held for a readable time before the next one.
      const holdMs = silentLineHoldMs(lineText, clock.nowMs() - shownAtMs, reducedMotion);
      if (holdMs <= 0) {
        finishLine();
        return;
      }
      holdTimer = setTimeout(() => {
        holdTimer = null;
        finishLine();
      }, holdMs);
    };
    void finishPlayback();
    return () => {
      // Leaving the room, a new line, a pause or the learner's own tap ends the wait.
      cancelled = true;
      if (holdTimer !== null) clearTimeout(holdTimer);
      // Walked off to another room mid-line: the voice stops there, and nobody is heard from a
      // room the learner has left. The line was not heard out, so it is said again on the way back.
      if (sounding && roomNowRef.current !== saidIn) void clipPlayer.stop().catch(() => {});
    };
  }, [
    playbackCue,
    playbackLineKey,
    playbackClipId,
    playbackSpeakerId,
    playbackLineText,
    dispatchFamilyHouseInput,
    pack,
    snapshot.appearance.sex,
    clipPlayer,
    clock,
    reducedMotion,
    running,
    blockPlaybackForAction,
  ]);

  // Settle and task-help timeouts for Family House steps (e.g. q12SofiaPlays settle, q1TapDoor help).
  const fhStep = familyHouse?.step ?? null;
  const fhWaitsForTimeout = familyHouse?.waitsForTimeout === true;
  const fhHasPlayback = familyHouse?.playback != null;
  const fhChoiceCount = familyHouse?.choices.length ?? 0;
  const fhCanSpeak = familyHouse?.canSpeak === true;
  const fhNeedsSleep = familyHouse?.needsSleep === true;
  const fhTimedWait = house.waitMilliseconds;
  const houseTargets = house.targets;
  useEffect(() => {
    if (
      !running ||
      isFollowUpGated ||
      playbackCue === null ||
      fhStep === null ||
      !fhWaitsForTimeout ||
      fhHasPlayback ||
      fhChoiceCount > 0 ||
      fhNeedsSleep ||
      isListeningSpeech
    ) {
      return undefined;
    }
    // A timed wait the story sets (the unified quests say so) is short; waiting for help is long.
    // The runner path reads the step's own JSON; the graph is only for an engine that plays the house.
    const hasHelpLine =
      houseTargets !== null
        ? houseTargets.hasHelpLine
        : FAMILY_HOUSE_GRAPH[fhStep].help !== undefined;
    const isHelpWait = fhTimedWait !== null ? false : hasHelpLine || fhCanSpeak;
    const delayMs = isHelpWait ? 12_000 : reducedMotion ? 150 : 1200;
    const timer = setTimeout(() => {
      dispatchFamilyHouseInput(playbackCue, { kind: 'timeout' });
    }, delayMs);
    return () => {
      clearTimeout(timer);
    };
  }, [
    dispatchFamilyHouseInput,
    playbackCue,
    fhStep,
    fhWaitsForTimeout,
    fhHasPlayback,
    fhChoiceCount,
    fhCanSpeak,
    fhNeedsSleep,
    fhTimedWait,
    houseTargets,
    isListeningSpeech,
    reducedMotion,
    running,
    isFollowUpGated,
  ]);

  // Play prompt audio even in quiet mode (quiet mode mutes only the mic).
  const activePrompt = snapshot.activePrompt;
  useEffect(() => {
    setSpeechUnavailableMessage(null);
    if (activePrompt === null) return;
    setCaptionOverride(null);
    setLockedNotice(null);
  }, [activePrompt]);

  useEffect(() => {
    if (activePrompt?.clipId == null || !running) return undefined;
    let cancelled = false;
    void clipPlayer.play(activePrompt.clipId).catch(() => {
      if (!cancelled) {
        // Non-fatal clip error; caption remains visible.
      }
    });
    return () => {
      cancelled = true;
    };
  }, [activePrompt, clipPlayer, running]);

  // A notice about a closed door or room is said once, then goes: it never sits over the scene.
  useEffect(() => {
    if (lockedNotice === null) return undefined;
    const timer = setTimeout(() => {
      setLockedNotice(null);
    }, LOCKED_NOTICE_MS);
    return () => {
      clearTimeout(timer);
    };
  }, [lockedNotice]);

  const handlePlayClip = useCallback(
    (clipId: string) => {
      void clipPlayer.play(clipId).catch(() => {});
    },
    [clipPlayer],
  );

  // Back in the room (from the town map, or the app opened again) with the task already set: its
  // line was said before the room was left and nothing is left to play, so the caption would be
  // empty. The step's own task line stands in until the next line is said. It is a line to read
  // again, not someone talking: nobody is animated for it and "Tap her" is not taken as answered.
  //
  // Straight back from the town map at the same step, it is the very line that was on the caption
  // when the room was left, with who said it and its recording: a step that says nothing itself
  // (handing the glass over) is still about the last thing asked, not the quest's opening line.
  const restingCaption = useMemo(() => {
    if (familyHouse === null || captionOverride !== null || activePrompt !== null) return null;
    if (familyHouse.playback !== null) return null;
    if (familyHouse.step === 'q15Done' || familyHouse.needsSleep) return null;
    if (houseLine !== null) return houseLine;
    const phase = (house.script() ?? readHouseScriptState(worldFlags))['headlessPhase'];
    return resolveHouseRestingCaption(
      pack,
      familyHouse,
      typeof phase === 'string' ? phase : 'task',
      snapshot.appearance.sex,
    );
  }, [
    activePrompt,
    captionOverride,
    familyHouse,
    house,
    houseLine,
    pack,
    snapshot.appearance.sex,
    worldFlags,
  ]);
  const shownCaption = captionOverride ?? restingCaption;

  const handleReplayLine = useCallback(() => {
    const clipId = activePrompt?.clipId ?? shownCaption?.clipId ?? null;
    if (clipId !== null) {
      handlePlayClip(clipId);
      return;
    }
    if (activePrompt !== null) {
      const event = engine.dispatch({ type: 'repeatPrompt' });
      if (event.type === 'townDialogueEvent' && event.clipId !== null) {
        handlePlayClip(event.clipId);
      }
    }
  }, [activePrompt, shownCaption?.clipId, engine, handlePlayClip]);

  const handleTargetTap = useCallback(
    (target: TownStageTarget) => {
      haptics.tick();
      setLockedNotice(null);
      // A tap the scripted house does not take is consumed, not a free-roam reaction.
      const scriptedHouse = familyHouse !== null && familyHouse.step !== 'q15Done';
      if (target.kind === 'actor') {
        if (familyHouse !== null) {
          const handled = dispatchFamilyHouseInput(familyHouse.cue, {
            kind: 'npc',
            id: target.id,
          });
          if (handled || scriptedHouse) return;
        }
        const event = engine.dispatch({ type: 'tapPerson', npcId: target.id });
        if (event.type === 'townDialogueEvent') {
          setCaptionOverride({
            text: event.text,
            speakerId: event.speakerId,
            clipId: event.clipId,
          });
          if (event.clipId !== null) handlePlayClip(event.clipId);
        }
        return;
      }

      if (target.kind === 'item') {
        const area = roomLayout?.touchAreas.find((a) => a.id === target.id);
        if (familyHouse !== null) {
          const action = resolveFamilyHouseTargetInput(
            activeRoomId,
            target.id,
            area?.itemId ?? null,
          );
          const handled = dispatchFamilyHouseInput(familyHouse.cue, action);
          if (handled) {
            // A door named or opened inside the room leaves the player where they stand.
            if (action.kind === 'door') resetPlayerIfRoomChanged(activeRoomId);
            return;
          }
          if (scriptedHouse) return;
        }
        const event = engine.dispatch({
          type: 'tapObject',
          touchAreaId: target.id,
          itemId: area?.itemId ?? null,
        });
        if (event.type === 'townObjectReactedEvent') {
          if (event.label !== null) {
            setCaptionOverride({
              text: event.label,
              speakerId: null,
              clipId: event.clipId,
            });
          }
          if (event.clipId !== null) handlePlayClip(event.clipId);
        } else if (event.type === 'townDialogueEvent') {
          setCaptionOverride({
            text: event.text,
            speakerId: event.speakerId,
            clipId: event.clipId,
          });
          if (event.clipId !== null) handlePlayClip(event.clipId);
        } else if (event.type === 'townNoOpEvent' && event.reason === 'item_locked') {
          setLockedNotice(TOWN_WORDING.lockedInteractionHint);
        }
      }
    },
    [
      activeRoomId,
      dispatchFamilyHouseInput,
      engine,
      familyHouse,
      handlePlayClip,
      haptics,
      resetPlayerIfRoomChanged,
      roomLayout?.touchAreas,
    ],
  );

  // A row of the list of what is in the room does what a tap on that person or thing in the scene
  // does: the player walks over first, so a drink is handed over from beside the person, not from
  // across the room while an earlier line or action is still going.
  const tapFromList = useCallback(
    (target: TownStageTarget): void => {
      const stage = stageHandleRef.current;
      if (stage === null) {
        handleTargetTap(target);
        return;
      }
      stage.tapTarget(target);
    },
    [handleTargetTap],
  );

  const guidedDoorIds = useMemo(
    () => new Set(stageSnapshot.doorways.filter((door) => door.highlighted).map((door) => door.id)),
    [stageSnapshot.doorways],
  );

  const handleOpenMap = useCallback(() => {
    cancelHouseActions();
    onOpenMap();
  }, [cancelHouseActions, onOpenMap]);

  const handleOpenCloset = useCallback(() => {
    cancelHouseActions();
    onOpenCloset();
  }, [cancelHouseActions, onOpenCloset]);

  /** A calm line under the scene: this room cannot be gone to yet. */
  const showRoomOpensLater = useCallback(
    (roomId: string): void => {
      setLockedNotice(
        TOWN_WORDING.roomOpensLaterHint(resolveRoomLabel(pack, roomId, snapshot.currentBuildingId)),
      );
    },
    [pack, snapshot.currentBuildingId],
  );

  const storyHeldDoor = house.doorHeldByStory;
  const handleDoorwayArrive = useCallback(
    (doorwayId: string) => {
      const doorway = roomLayout?.doorways.find((d) => d.id === doorwayId);
      if (doorway === undefined) return;
      if (doorway.targetKind === 'townMap') {
        handleOpenMap();
        return;
      }
      cancelHouseActions();
      if (familyHouse !== null) {
        const handled = dispatchFamilyHouseInput(familyHouse.cue, {
          kind: 'door',
          id: doorwayId,
        });
        // The story took the door (a knock, an opening, the way to the next room), or the learner
        // simply walked through it: every door of the house lets them through while it plays.
        if (handled) {
          resetPlayerIfRoomChanged(activeRoomId);
          return;
        }
        if (familyHouse.step !== 'q15Done') {
          // The door is the story's own to answer now and it has not yet (a line is still being
          // said). Nothing is shut, so there is nothing to say: the learner taps it again.
          if (storyHeldDoor()) return;
          // The engine itself would not let the learner through (one that plays the house itself
          // keeps its own doors shut): say so, never just nothing.
          if (doorway.targetRoomId !== null) {
            showRoomOpensLater(doorway.targetRoomId);
            return;
          }
        }
      }
      if (doorway.targetRoomId !== null) {
        const event = engine.dispatch({
          type: 'travelTo',
          buildingId: snapshot.currentBuildingId,
          roomId: doorway.targetRoomId,
        });
        resetPlayerIfRoomChanged(activeRoomId);
        // The door did not open (the task is not there yet): say so, never just nothing.
        if (event.type === 'townNoOpEvent') showRoomOpensLater(doorway.targetRoomId);
      }
    },
    [
      activeRoomId,
      cancelHouseActions,
      dispatchFamilyHouseInput,
      engine,
      familyHouse,
      handleOpenMap,
      pack,
      resetPlayerIfRoomChanged,
      roomLayout?.doorways,
      showRoomOpensLater,
      snapshot.currentBuildingId,
      storyHeldDoor,
    ],
  );

  const handleDoorwayTap = useCallback(
    (doorwayId: string) => {
      haptics.tick();
      setLockedNotice(null);
      if (stageHandleRef.current !== null) {
        stageHandleRef.current.walkToDoorway(doorwayId);
      } else {
        handleDoorwayArrive(doorwayId);
      }
    },
    [handleDoorwayArrive, haptics],
  );

  // The whole house is open while the unified story plays: every room can be picked on the house
  // map and walked to. Only an engine that plays the house itself still keeps rooms shut (it turns
  // the travel down), so there the map marks the rooms its story does not lead to yet.
  const lockedRoomIds = useMemo((): ReadonlySet<string> | undefined => {
    if (
      unifiedHouse ||
      familyHouse === null ||
      familyHouse.step === 'q15Done' ||
      activeRoomId === null
    ) {
      return undefined;
    }
    const open = familyHouseOpenRoomIds(
      pack,
      activeRoomId,
      FAMILY_HOUSE_GRAPH[familyHouse.step].room,
      familyHouse.doorTarget,
    );
    const building = snapshot.currentBuildingId;
    return new Set(
      Object.values(pack.rooms)
        .filter((room) => room.buildingId === building && !open.has(room.id))
        .map((room) => room.id),
    );
  }, [activeRoomId, familyHouse, pack, snapshot.currentBuildingId, unifiedHouse]);

  const walkHouseTo = house.walkTo;
  const handleSelectRoomFromSwitcher = useCallback(
    (roomId: string) => {
      if (roomId === activeRoomId) return;
      cancelHouseActions();
      // A room the map marks closed: the learner is told, and stays. Its doors are not tried, so a
      // pick can never stand in for a knock on a door the step asks for.
      if (lockedRoomIds?.has(roomId) === true) {
        showRoomOpensLater(roomId);
        return;
      }
      if (familyHouse !== null && familyHouse.step !== 'q15Done' && activeRoomId !== null) {
        if (walkHouseTo !== null) {
          // The unified house: the learner walks there door by door. The story comes along through
          // a door it leads them through, and is never answered by a pick where a step asks
          // something of a door (see the runner's `walkTo`).
          const arrived = walkHouseTo(roomId);
          resetPlayerIfRoomChanged(activeRoomId);
          // Not there, and not because the story holds a door for a line to end: the engine
          // itself turned the walk down, and the learner is told.
          if (!arrived && !storyHeldDoor()) showRoomOpensLater(roomId);
          return;
        }
        const hops = shortestFamilyHouseDoorPath(pack, activeRoomId, roomId);
        let movedAny = false;
        for (const hop of hops) {
          const liveView = house.readView();
          if (liveView === null) break;
          const handled = dispatchFamilyHouseInput(liveView.cue, {
            kind: 'door',
            id: hop.doorId,
          });
          if (!handled) break;
          movedAny = true;
        }
        if (movedAny) resetPlayerIfRoomChanged(activeRoomId);
        // The story does not lead there yet: the learner is told, and stays where they are.
        if (resolveActiveRoomId(pack, engine.state) !== roomId) showRoomOpensLater(roomId);
        return;
      }
      const event = engine.dispatch({
        type: 'travelTo',
        buildingId: snapshot.currentBuildingId,
        roomId,
      });
      resetPlayerIfRoomChanged(activeRoomId);
      if (event.type === 'townNoOpEvent') showRoomOpensLater(roomId);
    },
    [
      activeRoomId,
      cancelHouseActions,
      dispatchFamilyHouseInput,
      engine,
      familyHouse,
      house,
      lockedRoomIds,
      pack,
      resetPlayerIfRoomChanged,
      showRoomOpensLater,
      snapshot.currentBuildingId,
      storyHeldDoor,
      walkHouseTo,
    ],
  );

  const handleSubmitSpeech = useCallback(async (): Promise<void> => {
    const attempt = speechAttemptRef.current;
    const stillRunning = (): boolean => runningRef.current;
    if (!stillRunning()) return;
    let available: boolean;
    try {
      available = await speechListener.available();
    } catch {
      available = false;
    }
    // The screen went to the background (or closed) while the mic check was pending.
    if (attempt !== speechAttemptRef.current || !stillRunning()) return;
    if (!available) {
      setSpeechUnavailableMessage(TOWN_WORDING.micUnavailable);
      if (familyHouse?.canSpeak === true) {
        setFamilyHouseSpeech(false);
        dispatchFamilyHouseInput(familyHouse.cue, { kind: 'speechUnavailable' });
      } else if (activePrompt?.kind === 'speaking') {
        // Switch only this session to quiet-mode input without permanently persisting quiet mode.
        engine.dispatch({ type: 'setQuietMode', enabled: true });
      }
      return;
    }

    setSpeechUnavailableMessage(null);
    let turn: SpeechTurn;
    try {
      turn = speechListener.listen({
        locale: pack.language.recognitionLocale,
        limitMs: 6000,
        maxAlternatives: 5,
      });
    } catch {
      setSpeechUnavailableMessage(TOWN_WORDING.micUnavailable);
      return;
    }
    activeSpeechTurnRef.current = turn;
    setIsListeningSpeech(true);
    let result: SpeechResult;
    try {
      result = await turn.result;
    } catch {
      if (activeSpeechTurnRef.current === turn) {
        activeSpeechTurnRef.current = null;
        setIsListeningSpeech(false);
        setSpeechUnavailableMessage(TOWN_WORDING.micUnavailable);
      }
      return;
    }
    if (activeSpeechTurnRef.current !== turn) {
      return;
    }
    activeSpeechTurnRef.current = null;
    setIsListeningSpeech(false);

    let isCorrect = false;
    if (familyHouse?.canSpeak === true) {
      const beforeSave = engine.exportSave();
      const handled = dispatchFamilyHouseInput(familyHouse.cue, {
        kind: 'speech',
        result,
      });
      if (handled) {
        isCorrect = house.speechAccepted(pack, familyHouse.step, beforeSave, engine.exportSave());
      }
    } else {
      const event = engine.dispatch({ type: 'submitSpeech', result });
      if (event.type === 'townSpeechOutcomeEvent') {
        isCorrect = event.kind === 'accepted';
        if (event.responseText !== null) {
          setCaptionOverride({
            text: event.responseText,
            speakerId: activePrompt?.speakerId ?? null,
            clipId: event.clipId,
          });
        }
        if (event.clipId !== null) handlePlayClip(event.clipId);
      }
    }

    setMicFeedbackState(isCorrect ? 'right' : 'notYet');
    if (micTimerRef.current !== null) clearTimeout(micTimerRef.current);
    micTimerRef.current = setTimeout(() => {
      setMicFeedbackState(null);
    }, 900);
  }, [
    activePrompt?.kind,
    activePrompt?.speakerId,
    dispatchFamilyHouseInput,
    engine,
    familyHouse,
    handlePlayClip,
    house,
    pack,
    setFamilyHouseSpeech,
    speechListener,
  ]);

  const handleMicPress = useCallback(async (): Promise<void> => {
    setMicBusy(true);
    try {
      await handleSubmitSpeech();
    } finally {
      setMicBusy(false);
    }
  }, [handleSubmitSpeech]);

  const handleToggleQuietMode = useCallback(() => {
    const next = !snapshot.quietMode;
    engine.dispatch({ type: 'setQuietMode', enabled: next });
    void persistQuietMode(townStore, next);
  }, [engine, snapshot.quietMode, townStore]);

  const handleToggleTips = useCallback(
    (enabled: boolean) => {
      const next: FirstQuestTipsState = {
        ...tipsState,
        disabled: !enabled,
      };
      setTipsState(next);
      void persistTipsState(townStore, next);
    },
    [tipsState, townStore],
  );

  const handleDismissTip = useCallback(
    (tipKey: string) => {
      const next: FirstQuestTipsState = {
        ...tipsState,
        seenSteps: [...new Set([...tipsState.seenSteps, tipKey])],
      };
      setTipsState(next);
      void persistTipsState(townStore, next);
    },
    [tipsState, townStore],
  );

  // The ring tip says "Tap it for tasks": opening the tasks is doing just that, so it is done with.
  const ringTipStep = familyHouse === null ? null : ringTipKey(familyHouse.step);
  const handleOpenQuests = useCallback(() => {
    setQuestSheetOpen(true);
    if (ringTipStep !== null && !tipsState.seenSteps.includes(ringTipStep)) {
      handleDismissTip(ringTipStep);
    }
  }, [handleDismissTip, ringTipStep, tipsState.seenSteps]);

  const handleBuyItem = useCallback(
    (itemId: string) => {
      const event = engine.dispatch({ type: 'buyItem', itemId, count: 1 });
      if (event.type === 'townNoOpEvent') {
        setShopFeedback(TOWN_WORDING.buyFailedMessage(event.reason));
      } else {
        setShopFeedback(null);
        haptics.unlock();
      }
    },
    [engine, haptics],
  );

  const handlePlaceItem = useCallback(
    (itemId: string) => {
      engine.dispatch({ type: 'placeHomeItem', itemId, spotId: null });
    },
    [engine],
  );

  const npcIdsInRoom = useMemo(
    () => stageSnapshot.actors.filter((a) => a.kind === 'npc').map((a) => a.id),
    [stageSnapshot.actors],
  );

  const shopCatalogIds = useMemo(
    () => resolveShopCatalogIds(engine, saved, snapshot),
    [engine, saved, snapshot],
  );

  const hasA1DueReview = useMemo(() => {
    if (progressRevision < 0 || !isA1KidMode) return false;
    return hasEligibleA1DueReview(engine, pack, progress, snapshot, clock.nowMs());
  }, [clock, engine, isA1KidMode, pack, progress, progressRevision, snapshot]);

  const hasA1ExtraIntro =
    typeof caps.startA1ExtraIntroPrompt === 'function' &&
    (caps.pendingA1ExtraIntroIds?.length ?? 0) > 0;
  const extraRoomTargets = useMemo(
    () => extraFamilyHouseRoomTargets(activeRoomId, familyHouse, worldFlags),
    [activeRoomId, familyHouse, worldFlags],
  );
  const questInfo = resolveActiveQuestInfo(pack, familyHouse, snapshot.appearance.sex);
  const companion = resolveCompanionNpc(engine, pack);
  const companionName =
    resolveNpcShortName(pack, companion?.id ?? 'mama') ?? TOWN_WORDING.companionFallbackName;

  const handleStartA1DueReview = (): void => {
    setQuestSheetOpen(false);
    const prompt = caps.startA1DuePrompt?.();
    if (prompt?.clipId != null) handlePlayClip(prompt.clipId);
  };
  const handleStartA1ExtraIntro = (): void => {
    setQuestSheetOpen(false);
    const prompt = caps.startA1ExtraIntroPrompt?.();
    if (prompt?.clipId != null) handlePlayClip(prompt.clipId);
  };
  // While a story quest is on, the everyday things that wait beside it (a review, more words)
  // live in the task list, not over the scene.
  const scriptedHouse = familyHouse !== null && familyHouse.step !== 'q15Done';
  const sheetCues: RoomCuesProps = {
    hasA1DueReview,
    hasA1ExtraIntro,
    examHandoff: null,
    showGrowUp: false,
    onStartA1DueReview: handleStartA1DueReview,
    onStartA1ExtraIntro: handleStartA1ExtraIntro,
    onStartStageExam,
    onStartGrowUp,
  };

  const dockedFamilyHouse = useMemo(
    () =>
      familyHouse !== null && isFollowUpGated
        ? { ...familyHouse, choices: [] as const }
        : familyHouse,
    [familyHouse, isFollowUpGated],
  );

  return (
    <NocheScreen className="town-room-screen" as="main">
      <StageView
        snapshot={stageSnapshot}
        pack={pack}
        roomLayout={roomLayout}
        assets={assets}
        active={active}
        stageHandleRef={stageHandleRef}
        onTargetTap={handleTargetTap}
        onDoorwayArrive={handleDoorwayArrive}
        onActionEvent={handleActionEvent}
        onStageHands={carried.onStageHands}
        onPlayerWalkEnd={carried.onPlayerWalkEnd}
        transientItemIds={transientVesselIds}
        shuttersOpen={shuttersOpen}
      />

      <RoomHud
        pack={pack}
        snapshot={snapshot}
        roomLayout={roomLayout}
        isA1KidMode={isA1KidMode}
        isHome={isHome}
        canOpenCloset={canOpenCloset}
        familyHouse={familyHouse}
        a1Done={a1Done}
        a1ExamHandoff={a1ExamHandoff}
        canMoveOut={canMoveOut}
        hasA1DueReview={hasA1DueReview}
        hasA1ExtraIntro={hasA1ExtraIntro}
        itemsDrawerOpen={itemsDrawerOpen}
        roomTargetsOpen={roomTargetsOpen}
        onToggleRoomTargets={setRoomTargetsOpen}
        shopFeedback={shopFeedback}
        shopCatalogIds={shopCatalogIds}
        priceOf={(id) => resolveItemPrice(engine, id)}
        isItemUnlocked={(id) => resolveIsItemUnlocked(engine, pack, snapshot, id)}
        npcIdsInRoom={npcIdsInRoom}
        extraRoomTargets={extraRoomTargets}
        onOpenMap={handleOpenMap}
        onOpenRoomSwitcher={() => {
          setRoomSwitcherOpen(true);
        }}
        onOpenQuests={handleOpenQuests}
        onOpenCloset={handleOpenCloset}
        onToggleItemsDrawer={(open) => {
          setShopFeedback(null);
          setItemsDrawerOpen(open);
        }}
        onBuyItem={handleBuyItem}
        onPlaceItem={handlePlaceItem}
        onStartA1DueReview={handleStartA1DueReview}
        onStartA1ExtraIntro={handleStartA1ExtraIntro}
        onStartStageExam={onStartStageExam}
        onStartGrowUp={onStartGrowUp}
        guidedDoorIds={guidedDoorIds}
        onTapNpc={(npcId) => {
          tapFromList({ kind: 'actor', id: npcId });
        }}
        onTapObject={(touchAreaId) => {
          tapFromList({ kind: 'item', id: touchAreaId });
        }}
        onTapDoorway={handleDoorwayTap}
      />

      {familyHouse !== null && familyHouse.step !== 'q15Done' && !wordMeaningOpen ? (
        <FirstQuestTipBanner
          step={familyHouse.step}
          tipsState={tipsState}
          companionName={companionName}
          // "Tap her" has done its job once Mamá is talking.
          personAnswered={captionOverride !== null || familyHouse.canSpeak}
          mic={{
            canSpeak: familyHouse.canSpeak && !familyHouse.needsSleep,
            quietMode: snapshot.quietMode,
            playing: familyHouse.playback !== null,
            capturing: micBusy || isListeningSpeech || micFeedbackState !== null,
          }}
          onDismissTip={handleDismissTip}
          onSkipAllTips={() => {
            handleToggleTips(false);
          }}
        />
      ) : null}

      <CaptionAndTurnDock
        pack={pack}
        dictionary={dictionary}
        phoneVoice={phoneVoice}
        roomId={activeRoomId}
        quietMode={snapshot.quietMode}
        activePrompt={activePrompt}
        activeCaptionText={shownCaption?.text ?? null}
        activeSpeakerId={shownCaption?.speakerId ?? null}
        activeClipId={shownCaption?.clipId ?? null}
        lockedNotice={lockedNotice}
        familyHouse={dockedFamilyHouse}
        speechListener={speechListener}
        speechUnavailableMessage={speechUnavailableMessage}
        micFeedbackState={micFeedbackState}
        onPlayClip={handlePlayClip}
        onReplayLine={handleReplayLine}
        onToggleQuietMode={handleToggleQuietMode}
        onWalkAway={() => {
          engine.dispatch({ type: 'walkAway' });
          setCaptionOverride(null);
          setLockedNotice(null);
        }}
        onSelectListeningOption={(itemId) => {
          const event = engine.dispatch({ type: 'submitListeningPick', itemId });
          if (event.type === 'townListeningOutcomeEvent' && event.correctionClipId !== null) {
            handlePlayClip(event.correctionClipId);
          }
        }}
        onSelectQuietBubble={(optionId) => {
          const event = engine.dispatch({ type: 'submitQuietBubble', optionId });
          if (event.type === 'townQuietReplyEvent') {
            setCaptionOverride({
              text: event.text,
              speakerId: activePrompt?.speakerId ?? null,
              clipId: event.clipId,
            });
            if (event.clipId !== null) handlePlayClip(event.clipId);
          }
        }}
        onConfirmWrongItem={() => {
          confirmWrongItemOnEngine(engine);
        }}
        onRetrySpeaking={() => {
          retrySpeakingOnEngine(engine);
        }}
        onSubmitSpeech={handleMicPress}
        onFamilyHouseChoice={(option: HouseChoice) => {
          if (familyHouse !== null) {
            dispatchFamilyHouseInput(familyHouse.cue, { kind: 'choice', option });
          }
        }}
        onUseHeldItem={() => {
          if (familyHouse !== null) {
            dispatchFamilyHouseInput(familyHouse.cue, { kind: 'useHeld' });
          }
        }}
        onSleepAtBedtime={() => {
          if (familyHouse !== null) {
            commitFamilyHouseBedtime(familyHouse.cue);
          } else {
            engine.dispatch({ type: 'sleepAtHome' });
          }
        }}
        onReturnToMap={handleOpenMap}
        onWordMeaningOpenChange={setWordMeaningOpen}
      />

      <RoomSwitcherDrawer
        open={roomSwitcherOpen}
        pack={pack}
        buildingId={snapshot.currentBuildingId}
        currentRoomId={activeRoomId}
        questTargetRoomId={questInfo?.targetRoomId ?? null}
        lockedRoomIds={lockedRoomIds}
        onSelectRoom={handleSelectRoomFromSwitcher}
        onOpenRoomTargets={() => {
          setRoomSwitcherOpen(false);
          setRoomTargetsOpen(true);
        }}
        onClose={() => {
          setRoomSwitcherOpen(false);
        }}
      />

      <TownQuestSheet
        open={questSheetOpen}
        pack={pack}
        dictionary={dictionary}
        phoneVoice={phoneVoice}
        learnerSex={snapshot.appearance.sex}
        familyHouse={familyHouse}
        activePlans={snapshot.activePlans}
        tipsState={tipsState}
        cues={scriptedHouse && hasRoomCues(sheetCues) ? <RoomCues {...sheetCues} /> : null}
        onClose={() => {
          setQuestSheetOpen(false);
        }}
        onPlayClip={handlePlayClip}
        onToggleTips={handleToggleTips}
      />
    </NocheScreen>
  );
}
