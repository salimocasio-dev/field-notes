import {
  markA1Done,
  type AppRoute,
  type CharacterAppearance,
  type TownPack,
  type TownSave,
  type TownStageAssetResolver,
} from '@coqui/contracts';
import {
  CourseText,
  NocheIconButton,
  NocheNextButton,
  NocheScreen,
  type CourseLanguage,
  typeClass,
} from '@coqui/ui';
import {
  useClock,
  useKeyValueStore,
  useProgressStore,
  useFamilyHouseQuests,
  useStorageSpace,
  useTownEngine,
  useTownPack,
} from '@coqui/wiring';
import {
  findCompanionNpc,
  shouldTriggerGrowUp,
  type A1StageExamHandoff,
} from '@coqui/world';
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState, useSyncExternalStore } from 'react';
import { CharacterCreatorScreen } from './character-creator.tsx';
import {
  firstCreatorAppearance,
  normalizePlayerAppearance,
  transitionKidToAdultAppearance,
} from './creator-catalog.ts';
import {
  resolveActiveHomeBuildingId,
  resolveAdultHomeDestination,
  resolveIsA1KidMode,
  worldCapabilitiesOf,
} from './engine-bridge.ts';
import {
  hasCreatedCharacter,
  hasMovedOut,
  isMapOpen,
  LIFE_STAGE_ADULT,
  lifeStageOf,
  persistAppearance,
  persistMapOpen,
  readQuietMode,
  readTownSave,
  resolveTownStore,
  supportsExternalSaveWrite,
  TOWN_STORAGE_SPACE,
} from './save-store.ts';
import { FAMILY_HOUSE_BUILDING_ID, unifiedFamilyHouseInProgress } from './family-house-guard.ts';
import type { HouseLineMemory } from './labels.ts';
import { TownMapScreen } from './town-map.tsx';
import { TownRoomScreen } from './town-room-screen.tsx';
import { TOWN_WORDING } from './wording.ts';

export type TownEntryMode =
  | 'firstCreator'
  | 'room'
  | 'map'
  | 'editCreator'
  | 'growUpSendOff'
  | 'growUpCreator';

export interface TownEntryScreenProps {
  readonly route: AppRoute;
  readonly pack?: TownPack | undefined;
  readonly assets?: TownStageAssetResolver | undefined;
  /** True only when this build or device holds the 3D model files; the creator preview then loads them, else it draws plain shapes. Default false. */
  readonly previewModels?: boolean | undefined;
  readonly onStartStageExam?: ((handoff: A1StageExamHandoff) => void) | undefined;
  /** False pauses the scene, audio and timers while the screen stays mounted. Default true. */
  readonly active?: boolean | undefined;
}

const DEFAULT_ASSETS: TownStageAssetResolver = (assetId: string) => assetId;

function GrowUpSendOffScreen({
  pack,
  onBack,
  onContinue,
}: {
  readonly pack: TownPack;
  readonly onBack: () => void;
  readonly onContinue: () => void;
}) {
  const engine = useTownEngine();
  const course: CourseLanguage = useMemo(
    () => ({
      lang: pack.language.code,
      dir: pack.language.direction,
      script: pack.language.script,
    }),
    [pack.language.code, pack.language.direction, pack.language.script],
  );

  const companion = findCompanionNpc(pack);
  const currentBuildingId = engine.state.currentBuildingId;
  const gatheredNpcs = useMemo(
    () =>
      Object.values(pack.npcs)
        .filter((npc) => npc.homeBuildingId === currentBuildingId || npc.id === companion?.id)
        .sort((a, b) => a.id.localeCompare(b.id)),
    [companion?.id, currentBuildingId, pack.npcs],
  );

  const sendOffLine = useMemo(() => {
    const rule = pack.dialogueRules.find((r) => r.criteria['event'] === 'grow_up_sendoff');
    return rule?.template.trim() || null;
  }, [pack.dialogueRules]);

  return (
    <NocheScreen className="town-grow-up-screen" as="main">
      <header className="town-creator-header">
        <NocheIconButton icon="back" label={TOWN_WORDING.back} onPress={onBack} />
        <h1 className={`${typeClass('pageTitle')} town-creator-header__title`}>
          {TOWN_WORDING.growUpTitle}
        </h1>
      </header>

      <p className={`${typeClass('bodyLarge')} town-grow-up__subtitle`}>
        {TOWN_WORDING.growUpSubtitle}
      </p>

      {gatheredNpcs.length > 0 ? (
        <div className="town-grow-up__cast" role="list">
          {gatheredNpcs.map((npc) => (
            <span key={npc.id} role="listitem" className="town-grow-up__npc-chip">
              <CourseText course={course} type="labelStrong">
                {npc.name}
              </CourseText>
            </span>
          ))}
        </div>
      ) : null}

      {sendOffLine !== null ? (
        <blockquote className="town-grow-up__line">
          <CourseText course={course} type="lessonPrompt">
            {sendOffLine}
          </CourseText>
        </blockquote>
      ) : null}

      <footer className="town-creator-footer">
        <NocheNextButton
          label={TOWN_WORDING.growUpChooseOutfitButton}
          onPress={onContinue}
        />
      </footer>
    </NocheScreen>
  );
}

export function TownEntryScreen({
  route,
  pack: packOverride,
  assets = DEFAULT_ASSETS,
  previewModels = false,
  onStartStageExam,
  active = true,
}: TownEntryScreenProps) {
  const wiredPack = useTownPack();
  const pack = packOverride ?? wiredPack;
  const engine = useTownEngine();
  const engineOwnsSave = supportsExternalSaveWrite(engine);
  const progress = useProgressStore();
  const clock = useClock();
  const fallbackStore = useKeyValueStore();
  const scopedStorage = useStorageSpace(TOWN_STORAGE_SPACE);

  const packCode = pack?.language.code ?? 'es';
  const townStore = useMemo(
    () => resolveTownStore(scopedStorage, fallbackStore, packCode),
    [scopedStorage, fallbackStore, packCode],
  );

  // Prefer the engine's live in-memory save so mounting never rolls back queued saves.
  // Only fall back to reading storage directly when a standalone engine has not loaded a save.
  const initialSave = useMemo<TownSave | null>(() => {
    const live = engine.exportSave();
    if (engineOwnsSave || hasCreatedCharacter(live)) {
      return live;
    }
    return readTownSave(townStore);
  }, [engine, engineOwnsSave, townStore]);
  const initializedRef = useRef(false);
  // The story line the room showed last, kept here while the map or the closet is up instead.
  const houseLineMemoryRef = useRef<HouseLineMemory | null>(null);

  useLayoutEffect(() => {
    if (initializedRef.current) return;
    initializedRef.current = true;
    if (!engineOwnsSave && initialSave !== null && !hasCreatedCharacter(engine.exportSave())) {
      engine.loadSave(initialSave);
    }
    const quiet = readQuietMode(townStore);
    if (quiet !== null && quiet !== engine.state.quietMode) {
      engine.dispatch({ type: 'setQuietMode', enabled: quiet });
    }
  }, [engine, engineOwnsSave, initialSave, townStore]);

  const snapshot = useSyncExternalStore(
    useCallback((cb: () => void) => engine.changes.subscribe(cb), [engine]),
    useCallback(() => engine.state, [engine]),
  );

  const [latestSave, setLatestSave] = useState<TownSave | null>(initialSave);
  const [lifeStage, setLifeStage] = useState(() =>
    lifeStageOf(initialSave, engine.state.learnerLevel),
  );
  const [movedOut, setMovedOut] = useState(() => hasMovedOut(initialSave));
  const [growUpHandledInSession, setGrowUpHandledInSession] = useState(false);
  const [growUpErrorText, setGrowUpErrorText] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [examStatusNote, setExamStatusNote] = useState<string | null>(null);

  const [mode, setMode] = useState<TownEntryMode>(() => {
    if (!hasCreatedCharacter(initialSave)) return 'firstCreator';
    if (
      shouldTriggerGrowUp(
        { learnerLevel: engine.state.learnerLevel },
        progress,
        initialSave,
        false,
      )
    ) {
      return 'growUpSendOff';
    }
    if (route.type === 'placeRoute') {
      return 'room';
    }
    if (route.type === 'tabRoute' && route.tab === 'map') {
      return 'map';
    }
    if (isMapOpen(townStore)) return 'map';
    return 'room';
  });

  const characterCreated = hasCreatedCharacter(latestSave);
  const routePlaceId = route.type === 'placeRoute' ? route.placeId : null;
  const routeTab = route.type === 'tabRoute' ? route.tab : null;

  const familyHouseQuests = useFamilyHouseQuests();
  // Read at the moment of the action (the live save), not from render.
  const houseInProgress = useCallback(
    () => unifiedFamilyHouseInProgress(engine, familyHouseQuests),
    [engine, familyHouseQuests],
  );
  // While the house is unfinished, travel is only for a learner outside it going in. Already in it,
  // the room is reopened as it is (a travel would reset the room and drop the remembered line).
  const houseBlocksTravel = useCallback(
    (buildingId: string): boolean =>
      houseInProgress() &&
      (buildingId !== FAMILY_HOUSE_BUILDING_ID || engine.state.currentBuildingId === FAMILY_HOUSE_BUILDING_ID),
    [engine, houseInProgress],
  );

  // React to incoming route changes (`placeRoute` or `tabRoute('map')`).
  useEffect(() => {
    if (!characterCreated) return;
    if (routePlaceId !== null) {
      if (!houseBlocksTravel(routePlaceId)) {
        engine.dispatch({ type: 'travelTo', buildingId: routePlaceId, roomId: null });
      }
      void persistMapOpen(townStore, false);
      setMode('room');
    } else if (routeTab === 'map') {
      void persistMapOpen(townStore, true);
      setMode('map');
    }
  }, [characterCreated, engine, houseBlocksTravel, routePlaceId, routeTab, townStore]);

  // Trigger Grow-Up if progress crosses into graduation during an active session.
  useEffect(() => {
    return progress.changes.subscribe(() => {
      if (
        hasCreatedCharacter(latestSave) &&
        mode === 'room' &&
        shouldTriggerGrowUp(
          { learnerLevel: engine.state.learnerLevel },
          progress,
          latestSave,
          growUpHandledInSession,
        )
      ) {
        setMode('growUpSendOff');
      }
    });
  }, [engine, growUpHandledInSession, latestSave, mode, progress]);

  const effectiveCreatorLevel =
    lifeStage === LIFE_STAGE_ADULT || movedOut
      ? engine.state.learnerLevel === 'a1'
        ? 'a2'
        : engine.state.learnerLevel
      : engine.state.learnerLevel;

  const liveSave = useMemo(() => engine.exportSave(), [engine, snapshot]);
  const a1Done =
    'a1Done' in progress && typeof progress.a1Done === 'boolean'
      ? progress.a1Done
      : progress.levelResult?.['a1Done'] === true;
  const isA1KidMode = resolveIsA1KidMode(engine, liveSave, snapshot);
  const activeHomeBuildingId =
    pack !== undefined
      ? resolveActiveHomeBuildingId(engine, pack, liveSave, a1Done)
      : 'home';

  const openMap = useCallback(() => {
    void persistMapOpen(townStore, true);
    setMode('map');
  }, [townStore]);

  const openRoom = useCallback(() => {
    void persistMapOpen(townStore, false);
    setMode('room');
  }, [townStore]);

  const handleFirstOrEditConfirm = useCallback(
    async (appearance: CharacterAppearance) => {
      setSaving(true);
      setGrowUpErrorText(null);
      try {
        const normalized = normalizePlayerAppearance(appearance);
        if (!engineOwnsSave) {
          engine.dispatch({ type: 'updateAppearance', appearance: normalized });
        }
        const saved = await persistAppearance({
          store: townStore,
          appearance: normalized,
          engine,
          clock,
          lifeStage,
          movedOut,
        });
        setLatestSave(saved);
        openRoom();
      } catch {
        setGrowUpErrorText(TOWN_WORDING.growUpSaveError);
      } finally {
        setSaving(false);
      }
    },
    [clock, engine, engineOwnsSave, lifeStage, movedOut, openRoom, townStore],
  );

  const handleGrowUpConfirm = useCallback(
    async (appearance: CharacterAppearance) => {
      setSaving(true);
      setGrowUpErrorText(null);
      try {
        const adultAppearance = normalizePlayerAppearance(appearance);
        const caps = worldCapabilitiesOf(engine);
        const destination =
          pack !== undefined
            ? resolveAdultHomeDestination(pack)
            : { buildingId: 'home', roomId: 'home_living' };

        markA1Done(progress);
        let targetBuildingId = destination.buildingId;
        let targetRoomId = destination.roomId;
        if (typeof caps.completeMoveOut === 'function') {
          const moved = caps.completeMoveOut(adultAppearance);
          if (moved !== null) {
            targetBuildingId = moved.buildingId;
            targetRoomId = moved.roomId;
          }
        }
        const saved = await persistAppearance({
          store: townStore,
          appearance: adultAppearance,
          engine,
          clock,
          lifeStage: LIFE_STAGE_ADULT,
          movedOut: true,
          currentBuildingId: targetBuildingId,
          currentRoomId: targetRoomId,
        });
        setLatestSave(saved);
        setLifeStage(LIFE_STAGE_ADULT);
        setMovedOut(true);
        setGrowUpHandledInSession(true);
        openRoom();
      } catch {
        setGrowUpErrorText(TOWN_WORDING.growUpSaveError);
      } finally {
        setSaving(false);
      }
    },
    [clock, engine, openRoom, pack, progress, townStore],
  );

  if (pack === undefined) {
    return (
      <NocheScreen className="town-empty-screen" as="main">
        <p className={typeClass('bodyLarge')} role="status">
          {TOWN_WORDING.noRoomAvailable}
        </p>
      </NocheScreen>
    );
  }

  if (mode === 'firstCreator') {
    const initial = normalizePlayerAppearance(
      firstCreatorAppearance(latestSave?.appearance, effectiveCreatorLevel),
    );
    return (
      <CharacterCreatorScreen
        mode="firstCreator"
        learnerLevel={effectiveCreatorLevel}
        initialAppearance={initial}
        errorText={growUpErrorText}
        saving={saving}
        assets={previewModels ? assets : undefined}
        active={active}
        onConfirm={(appearance) => {
          void handleFirstOrEditConfirm(appearance);
        }}
      />
    );
  }

  if (mode === 'editCreator') {
    return (
      <CharacterCreatorScreen
        mode="editCreator"
        learnerLevel={effectiveCreatorLevel}
        initialAppearance={normalizePlayerAppearance(engine.state.appearance)}
        errorText={growUpErrorText}
        saving={saving}
        assets={previewModels ? assets : undefined}
        active={active}
        onBack={openRoom}
        onConfirm={(appearance) => {
          void handleFirstOrEditConfirm(appearance);
        }}
      />
    );
  }

  if (mode === 'growUpSendOff') {
    return (
      <GrowUpSendOffScreen
        pack={pack}
        onBack={() => {
          setGrowUpHandledInSession(true);
          openRoom();
        }}
        onContinue={() => {
          setGrowUpErrorText(null);
          setMode('growUpCreator');
        }}
      />
    );
  }

  if (mode === 'growUpCreator') {
    const adultInitial = transitionKidToAdultAppearance(engine.state.appearance);
    return (
      <CharacterCreatorScreen
        mode="growUpCreator"
        learnerLevel="a2"
        initialAppearance={adultInitial}
        errorText={growUpErrorText}
        saving={saving}
        assets={previewModels ? assets : undefined}
        active={active}
        onBack={() => {
          setMode('growUpSendOff');
        }}
        onConfirm={(appearance) => {
          void handleGrowUpConfirm(appearance);
        }}
      />
    );
  }

  if (mode === 'map') {
    return (
      <TownMapScreen
        pack={pack}
        snapshot={snapshot}
        isA1KidMode={isA1KidMode}
        activeHomeBuildingId={activeHomeBuildingId}
        onTravel={(buildingId) => {
          if (houseBlocksTravel(buildingId)) {
            openRoom();
            return true;
          }
          const event = engine.dispatch({ type: 'travelTo', buildingId, roomId: null });
          if (event.type === 'townTravelledEvent') {
            openRoom();
            return true;
          }
          // Already there (the story keeps the learner in its room): back to the room, not a "no".
          if (buildingId === snapshot.currentBuildingId) {
            openRoom();
            return true;
          }
          return false;
        }}
        onSleep={() => {
          if (houseInProgress()) {
            openRoom();
            return;
          }
          engine.dispatch({ type: 'sleepAtHome' });
        }}
        onBackToRoom={openRoom}
      />
    );
  }

  return (
    <div className="town-entry-host">
      {examStatusNote !== null ? (
        <p className={`${typeClass('bodySmall')} town-exam-status`} role="status">
          {examStatusNote}
        </p>
      ) : null}
      <TownRoomScreen
        pack={pack}
        packCode={packCode}
        assets={assets}
        active={active}
        onOpenMap={openMap}
        onOpenCloset={() => {
          setGrowUpErrorText(null);
          setMode('editCreator');
        }}
        onStartStageExam={(handoff) => {
          if (onStartStageExam !== undefined) {
            onStartStageExam(handoff);
          } else {
            setExamStatusNote(`${TOWN_WORDING.takeA1DeleExamButton}: ${handoff.stage.toUpperCase()}`);
          }
        }}
        onStartGrowUp={() => {
          setGrowUpErrorText(null);
          setMode('growUpSendOff');
        }}
        lineMemory={houseLineMemoryRef}
      />
    </div>
  );
}
