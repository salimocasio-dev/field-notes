import type { TownPack, TownRoomLayout, TownSnapshot } from '@coqui/contracts';
import { CourseText, NocheSheet, type CourseLanguage, typeClass } from '@coqui/ui';
import type { FamilyHouseRoomTarget } from './engine-bridge.ts';
import { resolveNpcName, resolveRoomLabel } from './labels.ts';
import { resolveRoomTargetRows } from './room-target-rows.ts';
import { TOWN_WORDING } from './wording.ts';

export interface RoomTargetsSheetProps {
  readonly open: boolean;
  readonly pack: TownPack;
  readonly course: CourseLanguage;
  readonly snapshot: TownSnapshot;
  readonly roomLayout: TownRoomLayout | undefined;
  readonly npcIdsInRoom: readonly string[];
  readonly extraRoomTargets: readonly FamilyHouseRoomTarget[];
  /** The doors the task sends the learner to right now. Only these rows stand out. */
  readonly guidedDoorIds?: ReadonlySet<string> | undefined;
  readonly onClose: () => void;
  readonly onTapNpc: (npcId: string) => void;
  readonly onTapObject: (touchAreaId: string, itemId: string | null) => void;
  readonly onTapDoorway: (doorwayId: string) => void;
}

/**
 * Everything tappable in the room as a list: people, things and doors. It replaces the old strip of
 * chips over the scene. Choosing a row closes the sheet, then does what tapping that thing does.
 * Every row looks the same, except a door the task is sending the learner to right now.
 */
export function RoomTargetsSheet({
  open,
  pack,
  course,
  snapshot,
  roomLayout,
  npcIdsInRoom,
  extraRoomTargets,
  guidedDoorIds,
  onClose,
  onTapNpc,
  onTapObject,
  onTapDoorway,
}: RoomTargetsSheetProps) {
  const targetRows = resolveRoomTargetRows(pack, roomLayout, extraRoomTargets);
  const choose = (action: () => void): void => {
    onClose();
    action();
  };

  return (
    <NocheSheet
      open={open}
      title={TOWN_WORDING.roomTargetsLabel}
      closeLabel={TOWN_WORDING.closeLabel}
      onClose={onClose}
    >
      <ul className="town-targets-list" aria-label={TOWN_WORDING.roomTargetsLabel}>
        {npcIdsInRoom.map((npcId) => {
          const name = resolveNpcName(pack, npcId) ?? npcId;
          return (
            <li key={`npc-${npcId}`}>
              <button
                type="button"
                className="noche-pressable town-target-row"
                aria-label={TOWN_WORDING.tapNpcSemantic(name)}
                onClick={() => {
                  choose(() => {
                    onTapNpc(npcId);
                  });
                }}
              >
                <CourseText course={course} type="rowTitle">
                  {name}
                </CourseText>
              </button>
            </li>
          );
        })}

        {targetRows.map((row) => (
          <li key={`${row.source}-${row.id}`}>
            <button
              type="button"
              className="noche-pressable town-target-row"
              aria-label={TOWN_WORDING.tapObjectSemantic(row.label)}
              onClick={() => {
                choose(() => {
                  onTapObject(row.id, row.itemId);
                });
              }}
            >
              <CourseText course={course} type="rowTitle">
                {row.label}
              </CourseText>
            </button>
          </li>
        ))}

        {(roomLayout?.doorways ?? []).map((door) => {
          const destLabel =
            door.targetKind === 'townMap'
              ? TOWN_WORDING.townMapButton
              : resolveRoomLabel(pack, door.targetRoomId, snapshot.currentBuildingId);
          return (
            <li key={`door-${door.id}`}>
              <button
                type="button"
                className="noche-pressable town-target-row town-target-row--door"
                data-guided={guidedDoorIds?.has(door.id) === true ? 'true' : 'false'}
                aria-label={TOWN_WORDING.returnDoorwaySemantic(destLabel)}
                onClick={() => {
                  choose(() => {
                    onTapDoorway(door.id);
                  });
                }}
              >
                <span className={typeClass('rowTitle')}>
                  {TOWN_WORDING.returnDoorwaySemantic(destLabel)}
                </span>
              </button>
            </li>
          );
        })}
      </ul>
    </NocheSheet>
  );
}
