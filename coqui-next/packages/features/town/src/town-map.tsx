import type { NeedArea, TownPack, TownSnapshot } from '@coqui/contracts';
import { filterActiveTownLayout } from '@coqui/town-overlays';
import {
  CourseText,
  NocheIcon,
  NocheOutlineButton,
  NocheScreen,
  type CourseLanguage,
  typeClass,
} from '@coqui/ui';
import { shortestStreetPath } from '@coqui/world';
import { useMemo, useState } from 'react';
import { resolveBuildingLabel } from './labels.ts';
import { TOWN_WORDING } from './wording.ts';

export interface TownMapScreenProps {
  readonly pack: TownPack;
  readonly snapshot: TownSnapshot;
  readonly isA1KidMode: boolean;
  readonly activeHomeBuildingId: string;
  /** Goes to the building. False when the town would not let the learner go there now. */
  readonly onTravel: (buildingId: string) => boolean;
  readonly onSleep: () => void;
  readonly onBackToRoom: () => void;
}

export function TownMapScreen({
  pack,
  snapshot,
  isA1KidMode,
  activeHomeBuildingId,
  onTravel,
  onSleep,
  onBackToRoom,
}: TownMapScreenProps) {
  const [statusMessage, setStatusMessage] = useState<string | null>(null);

  const course: CourseLanguage = useMemo(
    () => ({
      lang: pack.language.code,
      dir: pack.language.direction,
      script: pack.language.script,
    }),
    [pack.language.code, pack.language.direction, pack.language.script],
  );

  const layout = useMemo(() => filterActiveTownLayout(pack.layout), [pack.layout]);

  const currentNodeId = useMemo(
    () =>
      layout.buildings.find((building) => building.id === snapshot.currentBuildingId)?.nodeId ??
      null,
    [layout.buildings, snapshot.currentBuildingId],
  );

  const buildings = useMemo(() => {
    return layout.buildings.filter((building) => {
      if (isA1KidMode && activeHomeBuildingId !== 'home' && building.id === 'home') {
        return false;
      }
      return true;
    });
  }, [activeHomeBuildingId, isA1KidMode, layout.buildings]);

  const canSleepHere = snapshot.currentBuildingId === activeHomeBuildingId;

  return (
    <NocheScreen className="town-map-screen" as="main">
      <header className="town-map-header">
        <div className="town-map-header__meta">
          <span className={`${typeClass('labelStrong')} town-map-clock`}>
            {`${TOWN_WORDING.dayLabel(snapshot.townDay)} · ${TOWN_WORDING.timeBlockLabel(snapshot.timeBlock)}`}
          </span>
        </div>
        <div className="town-map-header__actions">
          {canSleepHere ? (
            <NocheOutlineButton
              label={TOWN_WORDING.sleepButton}
              onPress={() => {
                onSleep();
                setStatusMessage(TOWN_WORDING.wokeUpMessage);
              }}
            />
          ) : null}
          <NocheOutlineButton
            label={TOWN_WORDING.backToRoomButton}
            onPress={onBackToRoom}
          />
        </div>
      </header>

      <h1 className={`${typeClass('pageTitle')} town-map-title`}>
        {TOWN_WORDING.townMapButton}
      </h1>

      <div className="town-map-grid" role="list">
        {buildings.map((building) => {
          const unlocked = snapshot.unlockedBuildingIds.has(building.id);
          const isCurrent = building.id === snapshot.currentBuildingId;
          const label = resolveBuildingLabel(building, pack);
          const needsSet = snapshot.buildingNeeds[building.id];
          const topNeed: NeedArea | null =
            needsSet !== undefined && needsSet.size > 0
              ? ([...needsSet][0] ?? null)
              : null;
          const hasPlan = snapshot.activePlans.some((plan) => plan.buildingId === building.id);
          const routeHops =
            currentNodeId !== null
              ? shortestStreetPath(layout, currentNodeId, building.nodeId).length
              : 0;

          const ariaLabel = unlocked
            ? TOWN_WORDING.buildingOpenSemantic(label, {
                isCurrent,
                topNeed,
                hasPlan,
              })
            : TOWN_WORDING.buildingLockedSemantic(label);

          return (
            <button
              key={building.id}
              type="button"
              role="listitem"
              className="noche-pressable town-map-card"
              data-current={isCurrent ? 'true' : 'false'}
              data-locked={unlocked ? 'false' : 'true'}
              aria-current={isCurrent ? 'location' : undefined}
              aria-label={ariaLabel}
              onClick={() => {
                if (!unlocked) {
                  setStatusMessage(TOWN_WORDING.placeOpensLaterHint(label));
                  return;
                }
                setStatusMessage(null);
                // Open on the map, but the town still said no (a task is in the way).
                if (!onTravel(building.id)) {
                  setStatusMessage(TOWN_WORDING.placeOpensLaterHint(label));
                }
              }}
            >
              <div className="town-map-card__top">
                <CourseText course={course} type="rowTitle">
                  {label}
                </CourseText>
                {!unlocked ? <NocheIcon icon="lock" size={18} /> : null}
              </div>

              <div className="town-map-card__badges">
                {!unlocked ? (
                  <span className={`${typeClass('bodySmall')} town-map-badge`}>
                    {TOWN_WORDING.lockedBuildingLabel}
                  </span>
                ) : (
                  <span className={`${typeClass('bodySmall')} town-map-badge`}>
                    {TOWN_WORDING.routeHopsLabel(routeHops)}
                  </span>
                )}
                {topNeed !== null ? (
                  <span className={`${typeClass('labelStrong')} town-map-badge town-map-badge--need`}>
                    {TOWN_WORDING.needVisualSemantic(topNeed)}
                  </span>
                ) : null}
                {hasPlan ? (
                  <span className={`${typeClass('labelStrong')} town-map-badge town-map-badge--plan`}>
                    {TOWN_WORDING.planEncounterLabel}
                  </span>
                ) : null}
              </div>
            </button>
          );
        })}
      </div>

      {/* After the list and stuck above the tab bar: it is in view wherever the list is scrolled
          to, so a tap on a closed place always gets an answer the learner can see. */}
      <div className="town-map-status-slot">
        {statusMessage !== null ? (
          <p className={`${typeClass('bodySmall')} town-map-status`} role="status">
            {statusMessage}
          </p>
        ) : null}
      </div>
    </NocheScreen>
  );
}
