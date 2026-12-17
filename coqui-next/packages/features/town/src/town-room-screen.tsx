import {
  type SpeechResult,
  type TownPack,
  type TownSave,
  type TownStageAssetResolver,
  type TownStageTarget,
} from '@coqui/contracts';
import { NocheScreen, useReducedMotion } from '@coqui/ui';
import {
  useClipPlayer,
  useClock,
  useHaptics,
  useKeyValueStore,
  useProgressStore,
  useSpeechListener,
  useStorageSpace,
  useTownEngine,
  useWordDictionary,
} from '@coqui/wiring';
import {
  FAMILY_HOUSE_GRAPH,
  TownWorldEngine,
  type A1StageExamHandoff,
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
  resolveActiveQuestInfo,
  resolveBeatLine,
  resolveNpcName,
} from './labels.ts';
import { FirstQuestTipBanner, TownQuestSheet } from './quest-sheet.tsx';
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
import { TOWN_WORDING } from './wording.ts';

export interface TownRoomScreenProps {
  readonly pack: TownPack;
  readonly packCode: string;
  readonly assets: TownStageAssetResolver;
  readonly active: boolean;
  readonly onOpenMap: () => void;
  readonly onOpenCloset: () => void;
  readonly onStartStageExam: (handoff: A1StageExamHandoff) => void;
  readonly onStartGrowUp: () => void;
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
}: TownRoomScreenProps) {
  const engine = useTownEngine();
  const worldEngine = engine instanceof TownWorldEngine ? engine : null;
  const progress = useProgressStore();
  const clipPlayer = useClipPlayer();
  const speechListener = useSpeechListener();
  const dictionary = useWordDictionary();
  const clock = useClock();
  const haptics = useHaptics();
  const fallbackStore = useKeyValueStore();
  const scopedStorage = useStorageSpace(TOWN_STORAGE_SPACE);
  const townStore = useMemo(
    () => resolveTownStore(scopedStorage, fallbackStore, packCode),
    [scopedStorage, fallbackStore, packCode],
  );
  const reducedMotion = useReducedMotion();

  const snapshot = useSyncExternalStore(
    useCallback((cb: () => void) => engine.changes.subscribe(cb), [engine]),
    useCallback(() => engine.state, [engine]),
  );

  const a1Done = useSyncExternalStore(
    useCallback((cb: () => void) => progress.changes.subscribe(cb), [progress]),
    useCallback(() => {
      if ('a1Done' in progress && typeof progress.a1Done === 'boolean') {
        return progress.a1Done;
      }
      return progress.levelResult?.['a1Done'] === true;
    }, [progress]),
  );

  const [tipsState, setTipsState] = useState<FirstQuestTipsState>(() => readTipsState(townStore));
  const [questSheetOpen, setQuestSheetOpen] = useState(false);
  const [roomSwitcherOpen, setRoomSwitcherOpen] = useState(false);
  const [itemsDrawerOpen, setItemsDrawerOpen] = useState(false);
  const [shopFeedback, setShopFeedback] = useState<string | null>(null);
  const [speechUnavailableMessage, setSpeechUnavailableMessage] = useState<string | null>(null);
  const [micFeedbackState, setMicFeedbackState] = useState<'right' | 'notYet' | null>(null);
  const [captionOverride, setCaptionOverride] = useState<{
    readonly text: string;
    readonly speakerId: string | null;
    readonly clipId: string | null;
  } | null>(null);

  const stageHandleRef = useRef<StageViewHandle>(null);
  const micTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    return () => {
      if (micTimerRef.current !== null) clearTimeout(micTimerRef.current);
    };
  }, []);

  const saved: TownSave = useMemo(() => engine.exportSave(), [engine, snapshot]);
  const worldFlags = saved.worldFlags;
  const familyHouse = useMemo(() => worldEngine?.familyHouse ?? null, [worldEngine, snapshot]);
  const activeRoomId = resolveActiveRoomId(pack, snapshot);
  const roomLayout = activeRoomId !== null ? pack.rooms[activeRoomId] : undefined;

  const isA1KidMode = worldEngine?.isA1KidMode ?? snapshot.learnerLevel === 'a1';
  const activeHomeBuildingId = worldEngine?.activeHomeBuildingId ?? 'home';
  const isHome = snapshot.currentBuildingId === activeHomeBuildingId;
  const canOpenCloset = isHome && !isA1KidMode;

  const a1ExamHandoff = worldEngine?.a1ExamHandoff ?? null;
  const canMoveOut = worldEngine?.canMoveOut ?? false;

  const highlightedItemIds = useMemo(() => {
    const ids = new Set<string>();
    if (snapshot.activePrompt !== null) {
      for (const option of snapshot.activePrompt.options) {
        if (option.itemId !== null) ids.add(option.itemId);
      }
    }
    return ids;
  }, [snapshot.activePrompt]);

  const hiddenItemIds = useMemo(() => {
    const ids = new Set<string>();
    if (familyHouse?.heldPropId != null) {
      ids.add(familyHouse.heldPropId);
    }
    return ids;
  }, [familyHouse?.heldPropId]);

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
        highlightedItemIds,
        hiddenItemIds,
        activeSpeakerId,
      }),
    [
      pack,
      snapshot,
      worldFlags,
      reducedMotion,
      familyHouse,
      highlightedItemIds,
      hiddenItemIds,
      activeSpeakerId,
    ],
  );

  // Sync Family House beat playback to ClipPlayer + dispatch 'played'.
  const playbackCue = familyHouse?.cue ?? null;
  const playbackLineKey = familyHouse?.playback?.lineKey ?? null;
  const playbackClipId = familyHouse?.playback?.clipId ?? null;
  const playbackSpeakerId = familyHouse?.playback?.speakerId ?? null;
  useEffect(() => {
    if (
      playbackCue === null ||
      playbackLineKey === null ||
      playbackClipId === null ||
      playbackSpeakerId === null ||
      worldEngine === null
    ) {
      return undefined;
    }
    let cancelled = false;
    const lineText = resolveBeatLine(pack, playbackLineKey, snapshot.appearance.sex);
    if (lineText !== null) {
      setCaptionOverride((prev) =>
        prev?.text === lineText &&
        prev.speakerId === playbackSpeakerId &&
        prev.clipId === playbackClipId
          ? prev
          : {
              text: lineText,
              speakerId: playbackSpeakerId,
              clipId: playbackClipId,
            },
      );
    }
    const finishPlayback = async (): Promise<void> => {
      try {
        if (!snapshot.quietMode) {
          await clipPlayer.play(playbackClipId);
        } else {
          await Promise.resolve();
        }
      } catch {
        // Proceed cleanly even if playback fails or rejects.
      }
      if (cancelled) return;
      worldEngine.dispatchFamilyHouse(playbackCue, {
        kind: 'played',
        lineKey: playbackLineKey,
        clipId: playbackClipId,
      });
    };
    void finishPlayback();
    return () => {
      cancelled = true;
    };
  }, [
    playbackCue,
    playbackLineKey,
    playbackClipId,
    playbackSpeakerId,
    worldEngine,
    pack,
    snapshot.appearance.sex,
    snapshot.quietMode,
    clipPlayer,
  ]);

  // Settle / timeout support for Family House pauses (e.g. q12SofiaPlays, q14AbuelaRests).
  const fhStep = familyHouse?.step ?? null;
  const fhWaitsForTimeout = familyHouse?.waitsForTimeout === true;
  const fhHasPlayback = familyHouse?.playback != null;
  const fhChoiceCount = familyHouse?.choices.length ?? 0;
  const fhCanSpeak = familyHouse?.canSpeak === true;
  const fhNeedsSleep = familyHouse?.needsSleep === true;
  useEffect(() => {
    if (
      worldEngine === null ||
      playbackCue === null ||
      fhStep === null ||
      !fhWaitsForTimeout ||
      fhHasPlayback ||
      fhChoiceCount > 0 ||
      fhCanSpeak ||
      fhNeedsSleep
    ) {
      return undefined;
    }
    const stepSpec = FAMILY_HOUSE_GRAPH[fhStep];
    const isSettleOnly = stepSpec.help === undefined;
    if (!isSettleOnly) return undefined;
    const delayMs = reducedMotion ? 150 : 1200;
    const timer = setTimeout(() => {
      worldEngine.dispatchFamilyHouse(playbackCue, { kind: 'timeout' });
    }, delayMs);
    return () => {
      clearTimeout(timer);
    };
  }, [
    worldEngine,
    playbackCue,
    fhStep,
    fhWaitsForTimeout,
    fhHasPlayback,
    fhChoiceCount,
    fhCanSpeak,
    fhNeedsSleep,
    reducedMotion,
  ]);

  // Also play audio & show caption when standard activePrompt changes.
  const activePrompt = snapshot.activePrompt;
  useEffect(() => {
    setSpeechUnavailableMessage(null);
    if (activePrompt === null) return undefined;
    setCaptionOverride(null);
    if (activePrompt.clipId === null || snapshot.quietMode) return undefined;
    let cancelled = false;
    void clipPlayer.play(activePrompt.clipId).catch(() => {
      if (!cancelled) {
        // Non-fatal clip error; caption remains visible.
      }
    });
    return () => {
      cancelled = true;
    };
  }, [activePrompt, snapshot.quietMode, clipPlayer]);

  const handlePlayClip = useCallback(
    (clipId: string) => {
      if (snapshot.quietMode) return;
      void clipPlayer.play(clipId).catch(() => {});
    },
    [clipPlayer, snapshot.quietMode],
  );

  const handleReplayLine = useCallback(() => {
    const clipId = activePrompt?.clipId ?? captionOverride?.clipId ?? null;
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
  }, [activePrompt, captionOverride?.clipId, engine, handlePlayClip]);

  const handleTargetTap = useCallback(
    (target: TownStageTarget) => {
      haptics.tick();
      if (target.kind === 'actor') {
        if (familyHouse !== null && worldEngine !== null) {
          const handled = worldEngine.dispatchFamilyHouse(familyHouse.cue, {
            kind: 'npc',
            id: target.id,
          });
          if (handled) return;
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
        if (familyHouse !== null && worldEngine !== null) {
          const handled = worldEngine.dispatchFamilyHouse(familyHouse.cue, {
            kind: 'prop',
            id: target.id,
          });
          if (handled) return;
        }
        const area = roomLayout?.touchAreas.find((a) => a.id === target.id);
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
          setCaptionOverride({
            text: TOWN_WORDING.lockedInteractionHint,
            speakerId: null,
            clipId: null,
          });
        }
      }
    },
    [engine, familyHouse, handlePlayClip, haptics, roomLayout?.touchAreas, worldEngine],
  );

  const handleDoorwayArrive = useCallback(
    (doorwayId: string) => {
      const doorway = roomLayout?.doorways.find((d) => d.id === doorwayId);
      if (doorway === undefined) return;
      if (doorway.targetKind === 'townMap') {
        onOpenMap();
        return;
      }
      if (familyHouse !== null && worldEngine !== null) {
        const handled = worldEngine.dispatchFamilyHouse(familyHouse.cue, {
          kind: 'door',
          id: doorwayId,
        });
        if (handled) {
          stageHandleRef.current?.resetPlayerPosition();
          return;
        }
      }
      if (doorway.targetRoomId !== null) {
        engine.dispatch({
          type: 'travelTo',
          buildingId: snapshot.currentBuildingId,
          roomId: doorway.targetRoomId,
        });
        stageHandleRef.current?.resetPlayerPosition();
      }
    },
    [engine, familyHouse, onOpenMap, roomLayout?.doorways, snapshot.currentBuildingId, worldEngine],
  );

  const handleDoorwayTap = useCallback(
    (doorwayId: string) => {
      haptics.tick();
      if (stageHandleRef.current !== null) {
        stageHandleRef.current.walkToDoorway(doorwayId);
      } else {
        handleDoorwayArrive(doorwayId);
      }
    },
    [handleDoorwayArrive, haptics],
  );

  const handleSelectRoomFromSwitcher = useCallback(
    (roomId: string) => {
      if (roomId === activeRoomId) return;
      const directDoor = roomLayout?.doorways.find((d) => d.targetRoomId === roomId);
      if (directDoor !== undefined && familyHouse !== null && worldEngine !== null) {
        const handled = worldEngine.dispatchFamilyHouse(familyHouse.cue, {
          kind: 'door',
          id: directDoor.id,
        });
        if (handled) {
          stageHandleRef.current?.resetPlayerPosition();
          return;
        }
      }
      engine.dispatch({
        type: 'travelTo',
        buildingId: snapshot.currentBuildingId,
        roomId,
      });
      stageHandleRef.current?.resetPlayerPosition();
    },
    [
      activeRoomId,
      engine,
      familyHouse,
      roomLayout?.doorways,
      snapshot.currentBuildingId,
      worldEngine,
    ],
  );

  const handleSubmitSpeech = useCallback(async (): Promise<void> => {
    const available = await speechListener.available();
    if (!available) {
      setSpeechUnavailableMessage(TOWN_WORDING.micUnavailable);
      if (familyHouse?.canSpeak === true && worldEngine !== null) {
        worldEngine.setFamilyHouseSpeechAvailable(false);
        worldEngine.dispatchFamilyHouse(familyHouse.cue, { kind: 'speechUnavailable' });
      } else if (activePrompt?.kind === 'speaking') {
        engine.dispatch({ type: 'setQuietMode', enabled: true });
        void persistQuietMode(townStore, true);
      }
      return;
    }

    setSpeechUnavailableMessage(null);
    const turn = speechListener.listen({
      locale: pack.language.recognitionLocale,
      limitMs: 6000,
      maxAlternatives: 5,
    });
    const result: SpeechResult = await turn.result;

    let isCorrect = false;
    if (familyHouse?.canSpeak === true && worldEngine !== null) {
      isCorrect = worldEngine.dispatchFamilyHouse(familyHouse.cue, {
        kind: 'speech',
        result,
      });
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
    engine,
    familyHouse,
    handlePlayClip,
    pack.language.recognitionLocale,
    speechListener,
    townStore,
    worldEngine,
  ]);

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

  const handleDismissCurrentTip = useCallback(() => {
    if (familyHouse === null) return;
    const next: FirstQuestTipsState = {
      ...tipsState,
      seenSteps: [...new Set([...tipsState.seenSteps, familyHouse.step])],
    };
    setTipsState(next);
    void persistTipsState(townStore, next);
  }, [familyHouse, tipsState, townStore]);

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
    () => worldEngine?.dailyState.shopStock[snapshot.currentBuildingId] ?? [],
    [worldEngine, snapshot.currentBuildingId],
  );

  const hasA1DueReview = useMemo(() => {
    if (!isA1KidMode) return false;
    const nowMs = clock.nowMs();
    return progress.due('ear', nowMs).length > 0 || progress.due('mouth', nowMs).length > 0;
  }, [clock, isA1KidMode, progress]);

  const hasA1ExtraIntro = (worldEngine?.pendingA1ExtraIntroIds.length ?? 0) > 0;
  const questInfo = resolveActiveQuestInfo(pack, familyHouse, snapshot.appearance.sex);
  const companionName =
    resolveNpcName(pack, worldEngine?.companionNpc?.id ?? 'mama') ?? TOWN_WORDING.companionFallbackName;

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
        shopFeedback={shopFeedback}
        shopCatalogIds={shopCatalogIds}
        priceOf={(id) => worldEngine?.priceOf(id) ?? 0}
        isItemUnlocked={(id) => worldEngine?.isItemUnlocked(id) ?? true}
        npcIdsInRoom={npcIdsInRoom}
        onToggleQuietMode={handleToggleQuietMode}
        onOpenMap={onOpenMap}
        onOpenRoomSwitcher={() => {
          setRoomSwitcherOpen(true);
        }}
        onOpenQuests={() => {
          setQuestSheetOpen(true);
        }}
        onOpenCloset={onOpenCloset}
        onToggleItemsDrawer={(open) => {
          setShopFeedback(null);
          setItemsDrawerOpen(open);
        }}
        onBuyItem={handleBuyItem}
        onPlaceItem={handlePlaceItem}
        onStartA1DueReview={() => {
          const prompt = worldEngine?.startA1DuePrompt();
          if (prompt?.clipId != null) handlePlayClip(prompt.clipId);
        }}
        onStartA1ExtraIntro={() => {
          const prompt = worldEngine?.startA1ExtraIntroPrompt();
          if (prompt?.clipId != null) handlePlayClip(prompt.clipId);
        }}
        onStartStageExam={onStartStageExam}
        onStartGrowUp={onStartGrowUp}
        onTapNpc={(npcId) => {
          handleTargetTap({ kind: 'actor', id: npcId });
        }}
        onTapObject={(touchAreaId) => {
          handleTargetTap({ kind: 'item', id: touchAreaId });
        }}
        onTapDoorway={handleDoorwayTap}
      />

      {familyHouse !== null && familyHouse.step !== 'q15Done' ? (
        <FirstQuestTipBanner
          step={familyHouse.step}
          tipsState={tipsState}
          companionName={companionName}
          onDismissTip={handleDismissCurrentTip}
          onSkipAllTips={() => {
            handleToggleTips(false);
          }}
        />
      ) : null}

      <CaptionAndTurnDock
        pack={pack}
        dictionary={dictionary}
        roomId={activeRoomId}
        quietMode={snapshot.quietMode}
        activePrompt={activePrompt}
        activeCaptionText={captionOverride?.text ?? null}
        activeSpeakerId={captionOverride?.speakerId ?? null}
        activeClipId={captionOverride?.clipId ?? null}
        familyHouse={familyHouse}
        speechListener={speechListener}
        speechUnavailableMessage={speechUnavailableMessage}
        micFeedbackState={micFeedbackState}
        onPlayClip={handlePlayClip}
        onReplayLine={handleReplayLine}
        onWalkAway={() => {
          engine.dispatch({ type: 'walkAway' });
          setCaptionOverride(null);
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
          worldEngine?.confirmWrongSpokenItem();
        }}
        onRetrySpeaking={() => {
          worldEngine?.retrySpeakingPrompt();
        }}
        onSubmitSpeech={handleSubmitSpeech}
        onFamilyHouseChoice={(option: HouseChoice) => {
          if (familyHouse !== null && worldEngine !== null) {
            worldEngine.dispatchFamilyHouse(familyHouse.cue, { kind: 'choice', option });
          }
        }}
        onUseHeldItem={() => {
          if (familyHouse !== null && worldEngine !== null) {
            worldEngine.dispatchFamilyHouse(familyHouse.cue, { kind: 'useHeld' });
          }
        }}
        onSleepAtBedtime={() => {
          if (familyHouse !== null && worldEngine !== null) {
            worldEngine.commitFamilyHouseSleep(familyHouse.cue);
          } else {
            engine.dispatch({ type: 'sleepAtHome' });
          }
        }}
        onReturnToMap={onOpenMap}
      />

      <RoomSwitcherDrawer
        open={roomSwitcherOpen}
        pack={pack}
        buildingId={snapshot.currentBuildingId}
        currentRoomId={activeRoomId}
        questTargetRoomId={questInfo?.targetRoomId ?? null}
        onSelectRoom={handleSelectRoomFromSwitcher}
        onClose={() => {
          setRoomSwitcherOpen(false);
        }}
      />

      <TownQuestSheet
        open={questSheetOpen}
        pack={pack}
        dictionary={dictionary}
        learnerSex={snapshot.appearance.sex}
        familyHouse={familyHouse}
        activePlans={snapshot.activePlans}
        tipsState={tipsState}
        onClose={() => {
          setQuestSheetOpen(false);
        }}
        onReplayWord={(word) => {
          const clipId = pack.items[word]?.forms['clipId'] ?? null;
          if (clipId !== null) {
            handlePlayClip(clipId);
          }
        }}
        onToggleTips={handleToggleTips}
      />
    </NocheScreen>
  );
}
