import type { TownPack, TownRoomLayout } from '@coqui/contracts';
import { filterActiveTownRooms } from '@coqui/town-overlays';
import {
  CourseText,
  NocheIcon,
  NocheSheet,
  NocheOutlineButton,
  type CourseLanguage,
  typeClass,
} from '@coqui/ui';
import { FAMILY_HOUSE_ROOMS } from '@coqui/world';
import { useMemo } from 'react';
import { resolveRoomLabel } from './labels.ts';
import { TOWN_WORDING } from './wording.ts';

export interface RoomSwitcherDrawerProps {
  readonly open: boolean;
  readonly pack: TownPack;
  readonly buildingId: string;
  readonly currentRoomId: string | null;
  readonly questTargetRoomId: string | null;
  /**
   * The rooms the story does not lead to yet. Each is marked with a lock, so the learner can tell
   * before they pick one. A pick still answers: they are told it opens later, and stay put.
   */
  readonly lockedRoomIds?: ReadonlySet<string> | undefined;
  readonly onSelectRoom: (roomId: string) => void;
  /** Opens the list of people, things and doors of the room the learner is in. */
  readonly onOpenRoomTargets?: (() => void) | undefined;
  readonly onClose: () => void;
}

/**
 * The Family House rooms in the order you walk through the house: in from the street, through the
 * living room to the kitchen and the patio, then the bathroom and the bedroom, where the day ends.
 */
const HOUSE_ROOM_ORDER: readonly string[] = [
  FAMILY_HOUSE_ROOMS.front,
  FAMILY_HOUSE_ROOMS.living,
  FAMILY_HOUSE_ROOMS.kitchen,
  FAMILY_HOUSE_ROOMS.patio,
  FAMILY_HOUSE_ROOMS.bathroom,
  FAMILY_HOUSE_ROOMS.bedroom,
];

/**
 * Rooms in the order the house map lists them: the house's own walk-through order, never the
 * alphabet of their ids. A room that order does not know (another building's) comes after, with
 * the building's way in first.
 */
export function orderHouseMapRooms(
  rooms: readonly TownRoomLayout[],
  entryRoomId: string | null = null,
): readonly TownRoomLayout[] {
  const rank = (room: TownRoomLayout): number => {
    const known = HOUSE_ROOM_ORDER.indexOf(room.id);
    if (known >= 0) return known;
    return room.id === entryRoomId ? HOUSE_ROOM_ORDER.length : HOUSE_ROOM_ORDER.length + 1;
  };
  return [...rooms].sort((a, b) => rank(a) - rank(b) || a.id.localeCompare(b.id));
}

export function RoomSwitcherDrawer({
  open,
  pack,
  buildingId,
  currentRoomId,
  questTargetRoomId,
  lockedRoomIds,
  onSelectRoom,
  onOpenRoomTargets,
  onClose,
}: RoomSwitcherDrawerProps) {
  const course: CourseLanguage = useMemo(
    () => ({
      lang: pack.language.code,
      dir: pack.language.direction,
      script: pack.language.script,
    }),
    [pack.language.code, pack.language.direction, pack.language.script],
  );

  const buildingRooms = useMemo<readonly TownRoomLayout[]>(() => {
    const activeRooms = Object.values(filterActiveTownRooms(pack.rooms));
    const entryRoomId =
      pack.layout.buildings.find((building) => building.id === buildingId)?.entryRoomId ?? null;
    return orderHouseMapRooms(
      activeRooms.filter((room) => room.buildingId === buildingId),
      entryRoomId,
    );
  }, [buildingId, pack.layout.buildings, pack.rooms]);

  return (
    <NocheSheet
      open={open}
      title={TOWN_WORDING.housePlanTitle}
      closeLabel={TOWN_WORDING.housePlanCloseSemantic}
      onClose={onClose}
    >
      {/* A real list of real buttons: each row is announced as a button, in a list of six. */}
      <ul className="town-room-switcher">
        {buildingRooms.map((room) => {
          const isCurrent = room.id === currentRoomId;
          const isQuestTarget = room.id === questTargetRoomId && !isCurrent;
          const isLocked = !isCurrent && !isQuestTarget && lockedRoomIds?.has(room.id) === true;
          const roomLabel = resolveRoomLabel(pack, room.id, buildingId);
          return (
            <li key={room.id} className="town-room-switcher__row">
              <button
                type="button"
                className="noche-pressable town-room-switcher__tile"
                data-room={room.id}
                data-current={isCurrent ? 'true' : 'false'}
                data-target={isQuestTarget ? 'true' : 'false'}
                data-locked={isLocked ? 'true' : 'false'}
                aria-current={isCurrent ? 'location' : undefined}
                aria-label={TOWN_WORDING.housePlanRoomSemantic(roomLabel, { isCurrent, isLocked })}
                onClick={() => {
                  onSelectRoom(room.id);
                  onClose();
                }}
              >
                <CourseText course={course} type="rowTitle">
                  {roomLabel}
                </CourseText>
                <span className="town-room-switcher__meta">
                  {isCurrent ? (
                    <NocheIcon icon="check" size={16} />
                  ) : isQuestTarget ? (
                    <span className={typeClass('labelStrong')}>
                      {TOWN_WORDING.questCardActiveLabel}
                    </span>
                  ) : isLocked ? (
                    <NocheIcon icon="lock" size={16} />
                  ) : null}
                </span>
              </button>
            </li>
          );
        })}
      </ul>
      {onOpenRoomTargets !== undefined ? (
        <div className="town-room-switcher__more">
          <NocheOutlineButton label={TOWN_WORDING.roomTargetsOpenButton} onPress={onOpenRoomTargets} />
        </div>
      ) : null}
    </NocheSheet>
  );
}
