import type {
  TownPack,
  TownRoomLayout,
  TownSnapshot,
} from '@coqui/contracts';
import { filterActiveTownRooms } from '@coqui/town-overlays';
import {
  CourseText,
  NocheIconButton,
  NocheOutlineButton,
  NocheSheet,
  type CourseLanguage,
  typeClass,
} from '@coqui/ui';
import type { A1StageExamHandoff, FamilyHouseView } from '@coqui/world';
import { useMemo } from 'react';
import type { FamilyHouseRoomTarget } from './engine-bridge.ts';
import {
  activeNeedsForRoom,
  resolveActiveQuestInfo,
  resolveItemLabel,
  resolveRoomLabel,
} from './labels.ts';
import { hasRoomCues, NeedsRing, RoomCues, RoomPlate, type RoomCuesProps } from './hud-parts.tsx';
import { GoalRingButton } from './quest-sheet.tsx';
import { RoomTargetsSheet } from './room-targets-sheet.tsx';
import { TOWN_WORDING } from './wording.ts';

export interface RoomHudProps {
  readonly pack: TownPack;
  readonly snapshot: TownSnapshot;
  readonly roomLayout: TownRoomLayout | undefined;
  readonly isA1KidMode: boolean;
  readonly isHome: boolean;
  readonly canOpenCloset: boolean;
  readonly familyHouse: FamilyHouseView | null;
  readonly a1Done: boolean;
  readonly a1ExamHandoff: A1StageExamHandoff | null;
  readonly canMoveOut: boolean;
  readonly hasA1DueReview: boolean;
  readonly hasA1ExtraIntro: boolean;
  readonly itemsDrawerOpen: boolean;
  readonly roomTargetsOpen: boolean;
  readonly shopFeedback: string | null;
  readonly shopCatalogIds: readonly string[];
  readonly priceOf: (itemId: string) => number;
  readonly isItemUnlocked: (itemId: string) => boolean;
  readonly npcIdsInRoom: readonly string[];
  readonly extraRoomTargets?: readonly FamilyHouseRoomTarget[];
  /** The doors the task sends the learner to right now. */
  readonly guidedDoorIds?: ReadonlySet<string> | undefined;
  readonly onOpenMap: () => void;
  readonly onOpenRoomSwitcher: () => void;
  readonly onOpenQuests: () => void;
  readonly onOpenCloset: () => void;
  readonly onToggleItemsDrawer: (open: boolean) => void;
  readonly onToggleRoomTargets: (open: boolean) => void;
  readonly onBuyItem: (itemId: string) => void;
  readonly onPlaceItem: (itemId: string) => void;
  readonly onStartA1DueReview: () => void;
  readonly onStartA1ExtraIntro: () => void;
  readonly onStartStageExam: (handoff: A1StageExamHandoff) => void;
  readonly onStartGrowUp: () => void;
  readonly onTapNpc: (npcId: string) => void;
  readonly onTapObject: (touchAreaId: string, itemId: string | null) => void;
  readonly onTapDoorway: (doorwayId: string) => void;
}

export function RoomHud({
  pack,
  snapshot,
  roomLayout,
  isA1KidMode,
  isHome,
  canOpenCloset,
  familyHouse,
  a1Done,
  a1ExamHandoff,
  canMoveOut,
  hasA1DueReview,
  hasA1ExtraIntro,
  itemsDrawerOpen,
  roomTargetsOpen,
  shopFeedback,
  shopCatalogIds,
  priceOf,
  isItemUnlocked,
  npcIdsInRoom,
  extraRoomTargets = [],
  guidedDoorIds,
  onOpenMap,
  onOpenRoomSwitcher,
  onOpenQuests,
  onOpenCloset,
  onToggleItemsDrawer,
  onToggleRoomTargets,
  onBuyItem,
  onPlaceItem,
  onStartA1DueReview,
  onStartA1ExtraIntro,
  onStartStageExam,
  onStartGrowUp,
  onTapNpc,
  onTapObject,
  onTapDoorway,
}: RoomHudProps) {
  const course: CourseLanguage = useMemo(
    () => ({
      lang: pack.language.code,
      dir: pack.language.direction,
      script: pack.language.script,
    }),
    [pack.language.code, pack.language.direction, pack.language.script],
  );

  const roomName = resolveRoomLabel(pack, snapshot.currentRoomId, snapshot.currentBuildingId);
  const activeNeeds = activeNeedsForRoom(snapshot);
  const questInfo = resolveActiveQuestInfo(pack, familyHouse, snapshot.appearance.sex);

  const buildingRooms = useMemo(
    () =>
      Object.values(filterActiveTownRooms(pack.rooms)).filter(
        (room) => room.buildingId === snapshot.currentBuildingId,
      ),
    [pack.rooms, snapshot.currentBuildingId],
  );
  const showRoomSwitcher = buildingRooms.length > 1;
  const showItemsToggle = !isHome || snapshot.ownedHomeItems.length > 0;
  const showExamButton = a1ExamHandoff !== null && !a1Done;
  const showGrowUpButton = canMoveOut || (isA1KidMode && a1Done);
  // While the house story is being played, the room shows two things only: where you are and
  // how far along the goal is. Everything else waits for free roam.
  const scripted = familyHouse !== null && familyHouse.step !== 'q15Done';
  const showSecondRow = !scripted && (canOpenCloset || showItemsToggle);
  // The two milestones (the stage exam, growing up) always show. The everyday ones (a review,
  // more words) wait behind the goal ring while a story quest is on.
  const cues: RoomCuesProps = {
    hasA1DueReview: hasA1DueReview && !scripted,
    hasA1ExtraIntro: hasA1ExtraIntro && !scripted,
    examHandoff: showExamButton ? a1ExamHandoff : null,
    showGrowUp: showGrowUpButton,
    onStartA1DueReview,
    onStartA1ExtraIntro,
    onStartStageExam,
    onStartGrowUp,
  };
  const waitingBehindRing = scripted && (hasA1DueReview || hasA1ExtraIntro);

  return (
    <>
      <header className="town-hud-top" data-mode={scripted ? 'scripted' : 'free'}>
        <div className="town-hud-row">
          <div className="town-hud-start">
            <RoomPlate
              course={course}
              roomName={roomName}
              opens={showRoomSwitcher ? 'rooms' : 'targets'}
              onPress={
                showRoomSwitcher
                  ? onOpenRoomSwitcher
                  : () => {
                      onToggleRoomTargets(true);
                    }
              }
            />
          </div>

          <div className="town-hud-actions">
            {/* Off screen until the keyboard reaches it. Touch reaches the same list from the room
                plate: straight away in a one-room place, through the list of rooms otherwise. */}
            <span className="town-hud-chip town-hud-chip--quiet">
              <NocheIconButton
                icon="search"
                label={TOWN_WORDING.roomTargetsLabel}
                onPress={() => {
                  onToggleRoomTargets(true);
                }}
              />
            </span>

            {scripted ? null : <NeedsRing activeNeeds={activeNeeds} />}

            {questInfo !== null ? (
              <GoalRingButton
                sentence={questInfo.sentence}
                stepNumber={questInfo.stepNumber}
                stepCount={questInfo.stepCount}
                progressFraction={questInfo.progressFraction}
                done={familyHouse?.step === 'q15Done'}
                waiting={waitingBehindRing}
                onPress={onOpenQuests}
              />
            ) : (
              <span className="town-hud-chip">
                <NocheIconButton
                  icon="chapters"
                  label={TOWN_WORDING.howItWorks}
                  onPress={onOpenQuests}
                />
              </span>
            )}

            {/* The tab bar's Map disc is the screen's one orange thing, so this way to the town
                map is a quiet chip. It waits for free roam: the house story is played at home. */}
            {scripted ? null : (
              <span className="town-hud-chip">
                <NocheIconButton icon="map" label={TOWN_WORDING.townMapButton} onPress={onOpenMap} />
              </span>
            )}
          </div>
        </div>

        {showSecondRow ? (
          <div className="town-hud-quest-row">
            {canOpenCloset ? (
              <NocheOutlineButton
                label={TOWN_WORDING.closetButton}
                expand={false}
                onPress={onOpenCloset}
              />
            ) : null}
            {showItemsToggle ? (
              <NocheOutlineButton
                label={isHome ? TOWN_WORDING.homeItemsButton : TOWN_WORDING.shopItemsButton}
                expand={false}
                onPress={() => {
                  onToggleItemsDrawer(true);
                }}
              />
            ) : null}
          </div>
        ) : null}

        {hasRoomCues(cues) ? (
          <div className="town-hud-cues">
            <RoomCues {...cues} />
          </div>
        ) : null}
      </header>

      <RoomTargetsSheet
        open={roomTargetsOpen}
        pack={pack}
        course={course}
        snapshot={snapshot}
        roomLayout={roomLayout}
        npcIdsInRoom={npcIdsInRoom}
        extraRoomTargets={extraRoomTargets}
        guidedDoorIds={guidedDoorIds}
        onClose={() => {
          onToggleRoomTargets(false);
        }}
        onTapNpc={onTapNpc}
        onTapObject={onTapObject}
        onTapDoorway={onTapDoorway}
      />

      <NocheSheet
        open={itemsDrawerOpen}
        title={isHome ? TOWN_WORDING.homeItemsButton : TOWN_WORDING.shopItemsButton}
        closeLabel={TOWN_WORDING.closeLabel}
        onClose={() => {
          onToggleItemsDrawer(false);
        }}
      >
        <div className="town-items-drawer">
          {!isA1KidMode ? (
            <p className={`${typeClass('labelStrong')} town-items-coins`}>
              {TOWN_WORDING.coinsLabel(snapshot.money)}
            </p>
          ) : null}
          {shopFeedback !== null ? (
            <p className={`${typeClass('bodySmall')} town-items-feedback`} role="status">
              {shopFeedback}
            </p>
          ) : null}

          {isHome ? (
            snapshot.ownedHomeItems.length === 0 ? (
              <p className={`${typeClass('body')} town-items-empty`}>
                {TOWN_WORDING.homeItemsEmpty}
              </p>
            ) : (
              <ul className="town-items-list">
                {snapshot.ownedHomeItems.map((itemId) => {
                  const placed = snapshot.homeItemStates[itemId] === true;
                  const label = resolveItemLabel(pack, itemId);
                  return (
                    <li key={itemId} className="town-items-row">
                      <CourseText course={course} type="rowTitle">
                        {label}
                      </CourseText>
                      <NocheOutlineButton
                        label={placed ? TOWN_WORDING.placedLabel : TOWN_WORDING.placeAction}
                        onPress={() => {
                          onPlaceItem(itemId);
                        }}
                      />
                    </li>
                  );
                })}
              </ul>
            )
          ) : shopCatalogIds.length === 0 ? (
            <p className={`${typeClass('body')} town-items-empty`}>
              {TOWN_WORDING.shopEmpty}
            </p>
          ) : (
            <ul className="town-items-list">
              {shopCatalogIds.map((itemId) => {
                const label = resolveItemLabel(pack, itemId);
                const cost = priceOf(itemId);
                const unlocked = isItemUnlocked(itemId);
                return (
                  <li key={itemId} className="town-items-row">
                    <div className="town-items-row__info">
                      <CourseText course={course} type="rowTitle">
                        {label}
                      </CourseText>
                      <span className={`${typeClass('bodySmall')} town-items-row__price`}>
                        {String(cost)}
                      </span>
                    </div>
                    <NocheOutlineButton
                      label={unlocked ? TOWN_WORDING.buyAction : TOWN_WORDING.lockedBuildingLabel}
                      onPress={() => {
                        onBuyItem(itemId);
                      }}
                    />
                  </li>
                );
              })}
            </ul>
          )}
        </div>
      </NocheSheet>
    </>
  );
}
