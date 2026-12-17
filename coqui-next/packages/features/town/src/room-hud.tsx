import type {
  NeedArea,
  TownPack,
  TownRoomLayout,
  TownSnapshot,
} from '@coqui/contracts';
import { filterActiveTownRooms } from '@coqui/town-overlays';
import {
  CourseText,
  NocheIcon,
  NocheIconButton,
  NocheMapDisc,
  NocheOutlineButton,
  NochePill,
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
  resolveNpcName,
  resolveRoomLabel,
} from './labels.ts';
import { GoalRingButton } from './quest-sheet.tsx';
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
  readonly shopFeedback: string | null;
  readonly shopCatalogIds: readonly string[];
  readonly priceOf: (itemId: string) => number;
  readonly isItemUnlocked: (itemId: string) => boolean;
  readonly npcIdsInRoom: readonly string[];
  readonly extraRoomTargets?: readonly FamilyHouseRoomTarget[];
  readonly onOpenMap: () => void;
  readonly onOpenRoomSwitcher: () => void;
  readonly onOpenQuests: () => void;
  readonly onOpenCloset: () => void;
  readonly onToggleItemsDrawer: (open: boolean) => void;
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
  shopFeedback,
  shopCatalogIds,
  priceOf,
  isItemUnlocked,
  npcIdsInRoom,
  extraRoomTargets = [],
  onOpenMap,
  onOpenRoomSwitcher,
  onOpenQuests,
  onOpenCloset,
  onToggleItemsDrawer,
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
  const activeNeeds = activeNeedsForRoom(snapshot).slice(0, 2);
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

  return (
    <>
      <header className="town-hud-top">
        <div className="town-hud-row">
          <div className="town-hud-location">
            {showRoomSwitcher ? (
              <button
                type="button"
                className="noche-pressable town-room-pill"
                aria-label={TOWN_WORDING.housePlanToggleSemantic(roomName)}
                onClick={onOpenRoomSwitcher}
              >
                <CourseText course={course} type="buttonStrong">
                  {roomName}
                </CourseText>
                <NocheIcon icon="chevronDown" size={16} />
              </button>
            ) : (
              <span className="town-room-pill town-room-pill--static">
                <CourseText course={course} type="buttonStrong">
                  {roomName}
                </CourseText>
              </span>
            )}
            <span className={`${typeClass('bodySmall')} town-clock-pill`}>
              {`${TOWN_WORDING.dayLabel(snapshot.townDay)} · ${TOWN_WORDING.timeBlockLabel(snapshot.timeBlock)}`}
            </span>
            {!isA1KidMode ? (
              <span className={`${typeClass('labelStrong')} town-coins-pill`}>
                {String(snapshot.money)}
              </span>
            ) : null}
          </div>

          <div className="town-hud-actions">
            {activeNeeds.map((area: NeedArea) => (
              <span
                key={area}
                className={`${typeClass('labelStrong')} town-need-pill`}
                aria-label={TOWN_WORDING.needVisualSemantic(area)}
              >
                {TOWN_WORDING.needVisualSemantic(area)}
              </span>
            ))}

            {canOpenCloset ? (
              <NocheOutlineButton
                label={TOWN_WORDING.closetButton}
                onPress={onOpenCloset}
              />
            ) : null}

            {showItemsToggle ? (
              <NocheOutlineButton
                label={isHome ? TOWN_WORDING.homeItemsButton : TOWN_WORDING.shopItemsButton}
                onPress={() => {
                  onToggleItemsDrawer(true);
                }}
              />
            ) : null}

            {questInfo !== null ? (
              <GoalRingButton
                progressFraction={questInfo.progressFraction}
                sentence={questInfo.sentence}
                done={familyHouse?.step === 'q15Done'}
                onPress={onOpenQuests}
              />
            ) : (
              <NocheIconButton
                icon="chapters"
                label={TOWN_WORDING.howItWorks}
                onPress={onOpenQuests}
              />
            )}

            <NocheMapDisc label={TOWN_WORDING.townMapButton} onPress={onOpenMap} />
          </div>
        </div>

        {hasA1DueReview || hasA1ExtraIntro || showExamButton || showGrowUpButton ? (
          <div className="town-hud-cues">
            {hasA1DueReview ? (
              <NochePill
                label={TOWN_WORDING.a1DueReviewButton}
                ariaLabel={TOWN_WORDING.a1DueReviewSemantic()}
                onPress={onStartA1DueReview}
              />
            ) : null}
            {hasA1ExtraIntro ? (
              <NochePill
                label={TOWN_WORDING.a1ExtraIntroButton}
                ariaLabel={TOWN_WORDING.a1ExtraIntroSemantic()}
                onPress={onStartA1ExtraIntro}
              />
            ) : null}
            {showExamButton ? (
              <NocheOutlineButton
                label={TOWN_WORDING.takeA1DeleExamButton}
                onPress={() => {
                  onStartStageExam(a1ExamHandoff);
                }}
              />
            ) : null}
            {showGrowUpButton ? (
              <NocheOutlineButton
                label={TOWN_WORDING.a1GrowUpButton}
                ariaLabel={TOWN_WORDING.a1GrowUpSemantic()}
                onPress={onStartGrowUp}
              />
            ) : null}
          </div>
        ) : null}
      </header>

      <nav className="town-room-targets" aria-label={TOWN_WORDING.roomTargetsLabel}>
        {npcIdsInRoom.map((npcId) => {
          const name = resolveNpcName(pack, npcId) ?? npcId;
          return (
            <button
              key={`npc-${npcId}`}
              type="button"
              className="noche-pressable town-target-chip"
              aria-label={TOWN_WORDING.tapNpcSemantic(name)}
              onClick={() => {
                onTapNpc(npcId);
              }}
            >
              <CourseText course={course} type="button">
                {name}
              </CourseText>
            </button>
          );
        })}

        {(roomLayout?.touchAreas ?? []).map((area) => {
          const label =
            area.itemId !== null
              ? resolveItemLabel(pack, area.itemId)
              : TOWN_WORDING.itemFallbackLabel(area.id);
          return (
            <button
              key={`area-${area.id}`}
              type="button"
              className="noche-pressable town-target-chip"
              aria-label={TOWN_WORDING.tapObjectSemantic(label)}
              onClick={() => {
                onTapObject(area.id, area.itemId);
              }}
            >
              <CourseText course={course} type="button">
                {label}
              </CourseText>
            </button>
          );
        })}

        {extraRoomTargets.map((target) => {
          const label =
            target.itemId !== null
              ? resolveItemLabel(pack, target.itemId)
              : TOWN_WORDING.itemFallbackLabel(target.id);
          return (
            <button
              key={`extra-${target.id}`}
              type="button"
              className="noche-pressable town-target-chip"
              aria-label={TOWN_WORDING.tapObjectSemantic(label)}
              onClick={() => {
                onTapObject(target.id, target.itemId);
              }}
            >
              <CourseText course={course} type="button">
                {label}
              </CourseText>
            </button>
          );
        })}

        {(roomLayout?.doorways ?? []).map((door) => {
          const destLabel =
            door.targetKind === 'townMap'
              ? TOWN_WORDING.townMapButton
              : resolveRoomLabel(pack, door.targetRoomId, snapshot.currentBuildingId);
          return (
            <button
              key={`door-${door.id}`}
              type="button"
              className="noche-pressable town-target-chip town-target-chip--door"
              aria-label={TOWN_WORDING.returnDoorwaySemantic(destLabel)}
              onClick={() => {
                onTapDoorway(door.id);
              }}
            >
              <span className={typeClass('button')}>
                {TOWN_WORDING.returnDoorwaySemantic(destLabel)}
              </span>
            </button>
          );
        })}
      </nav>

      <NocheSheet
        open={itemsDrawerOpen}
        title={isHome ? TOWN_WORDING.homeItemsButton : TOWN_WORDING.shopItemsButton}
        closeLabel={TOWN_WORDING.closeLabel}
        onClose={() => {
          onToggleItemsDrawer(false);
        }}
      >
        <div className="town-items-drawer">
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
