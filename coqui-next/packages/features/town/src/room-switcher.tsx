import type { TownPack, TownRoomLayout } from '@coqui/contracts';
import { filterActiveTownRooms } from '@coqui/town-overlays';
import { CourseText, NocheIcon, NocheSheet, type CourseLanguage, typeClass } from '@coqui/ui';
import { useMemo } from 'react';
import { resolveRoomLabel } from './labels.ts';
import { TOWN_WORDING } from './wording.ts';

export interface RoomSwitcherDrawerProps {
  readonly open: boolean;
  readonly pack: TownPack;
  readonly buildingId: string;
  readonly currentRoomId: string | null;
  readonly questTargetRoomId: string | null;
  readonly onSelectRoom: (roomId: string) => void;
  readonly onClose: () => void;
}

export function RoomSwitcherDrawer({
  open,
  pack,
  buildingId,
  currentRoomId,
  questTargetRoomId,
  onSelectRoom,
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
    return activeRooms
      .filter((room) => room.buildingId === buildingId)
      .sort((a, b) => a.id.localeCompare(b.id));
  }, [buildingId, pack.rooms]);

  const currentRoomName = resolveRoomLabel(pack, currentRoomId, buildingId);

  return (
    <NocheSheet
      open={open}
      title={TOWN_WORDING.housePlanToggleSemantic(currentRoomName)}
      closeLabel={TOWN_WORDING.housePlanCloseSemantic}
      onClose={onClose}
    >
      <div className="town-room-switcher" role="list">
        {buildingRooms.map((room) => {
          const isCurrent = room.id === currentRoomId;
          const isQuestTarget = room.id === questTargetRoomId && !isCurrent;
          const roomLabel = resolveRoomLabel(pack, room.id, buildingId);
          return (
            <button
              key={room.id}
              type="button"
              role="listitem"
              className="noche-pressable town-room-switcher__tile"
              data-current={isCurrent ? 'true' : 'false'}
              data-target={isQuestTarget ? 'true' : 'false'}
              aria-current={isCurrent ? 'location' : undefined}
              aria-label={TOWN_WORDING.housePlanRoomSemantic(roomLabel, { isCurrent })}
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
                ) : null}
              </span>
            </button>
          );
        })}
      </div>
    </NocheSheet>
  );
}
