import {
  MOBILE_TOWN_STAGE_QUALITY,
  type TownActionEvent,
  type TownActionRequest,
  type TownActionSupport,
  type TownPack,
  type TownPoint,
  type TownRoomLayout,
  type TownStageAssetResolver,
  type TownStageCommand,
  type TownStageEvent,
  type TownStageSnapshot,
  type TownStageTarget,
  type TownStageViewport,
} from '@coqui/contracts';
import { getTownScene, worldPointToLayout } from '@coqui/town-scenes';
import { CourseText, NocheIcon, typeClass, useReducedMotion } from '@coqui/ui';
import { useEffect, useImperativeHandle, useLayoutEffect, useMemo, useRef, useState, type Ref } from 'react';
import { boundPropAtPoint } from './bound-prop-tap.ts';
import { resolveItemLabel, resolveRoomLabel } from './labels.ts';
import { PLAYER_ACTOR_ID } from './stage-snapshot.ts';
import { usePageVisible } from './use-page-visible.ts';
import { useTownStageSession, type TownStageSessionHandle } from './use-town-stage-session.ts';
import { TOWN_WORDING } from './wording.ts';

export interface StageFallbackTarget {
  readonly target: TownStageTarget;
  readonly label: string;
}

export interface StageViewHandle {
  send(command: TownStageCommand): boolean;
  actionSupport(): TownActionSupport | null;
  startAction(request: TownActionRequest): boolean;
  releaseAction(actionId: string): boolean;
  cancelAction(actionId: string): boolean;
  cancelAllActions(): void;
  walkToDoorway(doorwayId: string): void;
  resetPlayerPosition(): void;
}

export interface StageViewProps {
  readonly snapshot: TownStageSnapshot;
  readonly pack: TownPack;
  readonly roomLayout: TownRoomLayout | undefined;
  readonly assets: TownStageAssetResolver;
  readonly active: boolean;
  readonly stageHandleRef?: Ref<StageViewHandle>;
  readonly onTargetTap: (target: TownStageTarget) => void;
  readonly onDoorwayArrive: (doorwayId: string) => void;
  readonly onActionEvent?: ((event: TownActionEvent) => void) | undefined;
  readonly transientItemIds?: ReadonlySet<string> | undefined;
}

function useContainerViewport(mount: HTMLElement | null): TownStageViewport | null {
  const [viewport, setViewport] = useState<TownStageViewport | null>(null);
  useEffect(() => {
    if (mount === null) return undefined;
    const read = () => {
      const { clientWidth, clientHeight } = mount;
      const width = clientWidth > 0 ? clientWidth : 360;
      const height = clientHeight > 0 ? clientHeight : 480;
      setViewport({
        width,
        height,
        devicePixelRatio: typeof window === 'undefined' ? 1 : window.devicePixelRatio || 1,
      });
    };
    read();
    const observer = typeof ResizeObserver === 'function' ? new ResizeObserver(read) : null;
    observer?.observe(mount);
    window.addEventListener('resize', read);
    return () => {
      observer?.disconnect();
      window.removeEventListener('resize', read);
    };
  }, [mount]);
  return viewport;
}

interface MountedStageProps {
  readonly mount: HTMLElement;
  readonly viewport: TownStageViewport;
  readonly snapshot: TownStageSnapshot;
  readonly assets: TownStageAssetResolver;
  readonly active: boolean;
  readonly playerAtRef: React.RefObject<{ roomId: string | null; point: TownPoint | null }>;
  readonly onTargetTap: (target: TownStageTarget) => void;
  readonly onDoorwayArrive: (doorwayId: string) => void;
  readonly onActionEvent?: ((event: TownActionEvent) => void) | undefined;
  readonly onContextLostChange: (lost: boolean) => void;
  readonly onFatalError: () => void;
  readonly handleOutRef: React.RefObject<TownStageSessionHandle | null>;
  readonly walksRef: React.RefObject<
    Map<string, { readonly kind: 'point'; readonly point: TownPoint } | { readonly kind: 'doorway'; readonly doorwayId: string }>
  >;
  readonly commandSeqRef: React.RefObject<number>;
}

function MountedStage({
  mount,
  viewport,
  snapshot,
  assets,
  active,
  playerAtRef,
  onTargetTap,
  onDoorwayArrive,
  onActionEvent,
  onContextLostChange,
  onFatalError,
  handleOutRef,
  walksRef,
  commandSeqRef,
}: MountedStageProps) {
  const reducedMotion = useReducedMotion();

  const snapshotWithPosition = useMemo<TownStageSnapshot>(() => {
    const at = playerAtRef.current.roomId === snapshot.roomId ? playerAtRef.current.point : null;
    if (at === null) return snapshot;
    return {
      ...snapshot,
      reducedMotion,
      actors: snapshot.actors.map((actor) =>
        actor.id === PLAYER_ACTOR_ID ? { ...actor, position: at } : actor,
      ),
    };
  }, [snapshot, playerAtRef, reducedMotion]);

  const options = useMemo(
    () => ({
      initial: snapshotWithPosition,
      viewport,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets,
    }),
    [snapshotWithPosition, viewport, assets],
  );

  const stage = useTownStageSession({
    mount,
    options,
    active,
    onActionEvent,
    onEvent: (event: TownStageEvent) => {
      if (event.type === 'tap') {
        commandSeqRef.current += 1;
        const requestId = `town-${String(commandSeqRef.current)}`;
        if (event.target.kind === 'point') {
          const boundId = boundPropAtPoint(snapshot, event.point);
          if (boundId !== null) {
            const target: TownStageTarget = { kind: 'item', id: boundId };
            stage.send({ type: 'pulse', requestId, target });
            onTargetTap(target);
            return;
          }
          walksRef.current.set(requestId, { kind: 'point', point: event.point });
          stage.send({ type: 'walkTo', requestId, actorId: PLAYER_ACTOR_ID, to: event.point });
          return;
        }
        if (event.target.kind === 'doorway') {
          const doorwayId = event.target.id;
          const scene = snapshot.roomId !== null ? getTownScene(snapshot.roomId) : null;
          const doorway = scene?.doorways.find((d) => d.id === doorwayId);
          const approachPoint =
            scene !== null && doorway !== undefined
              ? worldPointToLayout(scene.floorSpace, doorway.walkTo)
              : event.point;
          walksRef.current.set(requestId, { kind: 'doorway', doorwayId });
          stage.send({ type: 'walkTo', requestId, actorId: PLAYER_ACTOR_ID, to: approachPoint });
          return;
        }
        stage.send({ type: 'pulse', requestId, target: event.target });
        onTargetTap(event.target);
        return;
      }

      if (event.type === 'completed' || event.type === 'rejected') {
        const pending = walksRef.current.get(event.requestId);
        walksRef.current.delete(event.requestId);
        if (pending === undefined) return;
        if (pending.kind === 'point') {
          if (event.type === 'completed') {
            playerAtRef.current = { roomId: snapshot.roomId, point: pending.point };
          }
          return;
        }
        if (event.type === 'completed') {
          onDoorwayArrive(pending.doorwayId);
        }
        return;
      }

      if (event.type === 'contextLost') {
        onContextLostChange(true);
        return;
      }
      if (event.type === 'contextRestored') {
        onContextLostChange(false);
        return;
      }
      if (event.type === 'error') {
        if (event.code === 'assetLoadFailed') {
          return;
        }
        onFatalError();
      }
    },
    onError: () => {
      onFatalError();
    },
  });

  useLayoutEffect(() => {
    handleOutRef.current = stage;
    return () => {
      if (handleOutRef.current === stage) {
        handleOutRef.current = null;
      }
    };
  }, [handleOutRef, stage]);

  return null;
}

export function StageView({
  snapshot,
  pack,
  roomLayout,
  assets,
  active,
  stageHandleRef,
  onTargetTap,
  onDoorwayArrive,
  onActionEvent,
  transientItemIds,
}: StageViewProps) {
  const [mount, setMount] = useState<HTMLElement | null>(null);
  const [contextLost, setContextLost] = useState(false);
  const [fatalError, setFatalError] = useState(false);
  const viewport = useContainerViewport(mount);
  const pageVisible = usePageVisible();
  const running = active && pageVisible;

  const playerAtRef = useRef<{ roomId: string | null; point: TownPoint | null }>({
    roomId: snapshot.roomId,
    point: null,
  });
  if (playerAtRef.current.roomId !== snapshot.roomId) {
    playerAtRef.current = { roomId: snapshot.roomId, point: null };
  }

  const stageHandle = useRef<TownStageSessionHandle | null>(null);
  const walksRef = useRef(
    new Map<
      string,
      { readonly kind: 'point'; readonly point: TownPoint } | { readonly kind: 'doorway'; readonly doorwayId: string }
    >(),
  );
  const commandSeqRef = useRef(0);

  useImperativeHandle(
    stageHandleRef,
    () => ({
      send(command: TownStageCommand): boolean {
        return stageHandle.current?.send(command) ?? false;
      },
      actionSupport(): TownActionSupport | null {
        return stageHandle.current?.actionSupport() ?? null;
      },
      startAction(request: TownActionRequest): boolean {
        return stageHandle.current?.startAction(request) ?? false;
      },
      releaseAction(actionId: string): boolean {
        return stageHandle.current?.releaseAction(actionId) ?? false;
      },
      cancelAction(actionId: string): boolean {
        return stageHandle.current?.cancelAction(actionId) ?? false;
      },
      cancelAllActions(): void {
        stageHandle.current?.cancelAllActions();
      },
      walkToDoorway(doorwayId: string): void {
        if (fatalError || stageHandle.current === null) {
          onDoorwayArrive(doorwayId);
          return;
        }
        const scene = snapshot.roomId !== null ? getTownScene(snapshot.roomId) : null;
        const door = scene?.doorways.find((d) => d.id === doorwayId);
        if (scene == null || door === undefined) {
          onDoorwayArrive(doorwayId);
          return;
        }
        commandSeqRef.current += 1;
        const requestId = `town-door-${String(commandSeqRef.current)}`;
        const to = worldPointToLayout(scene.floorSpace, door.walkTo);
        walksRef.current.set(requestId, { kind: 'doorway', doorwayId });
        const sent = stageHandle.current.send({
          type: 'walkTo',
          requestId,
          actorId: PLAYER_ACTOR_ID,
          to,
        });
        if (!sent) {
          walksRef.current.delete(requestId);
          onDoorwayArrive(doorwayId);
        }
      },
      resetPlayerPosition(): void {
        playerAtRef.current = { roomId: snapshot.roomId, point: null };
      },
    }),
    [fatalError, onDoorwayArrive, snapshot.roomId],
  );

  const course = useMemo(
    () => ({
      lang: pack.language.code,
      dir: pack.language.direction,
      script: pack.language.script,
    }),
    [pack.language.code, pack.language.direction, pack.language.script],
  );

  const roomName = resolveRoomLabel(pack, snapshot.roomId, snapshot.buildingId);

  return (
    <div
      className="town-stage-shell"
      aria-label={TOWN_WORDING.roomSceneSemantic(roomName)}
    >
      <div
        ref={setMount}
        className="town-stage-canvas"
        data-testid="town-stage-mount"
      />
      {!fatalError && mount !== null && viewport !== null ? (
        <MountedStage
          mount={mount}
          viewport={viewport}
          snapshot={snapshot}
          assets={assets}
          active={running}
          playerAtRef={playerAtRef}
          onTargetTap={onTargetTap}
          onDoorwayArrive={onDoorwayArrive}
          onActionEvent={onActionEvent}
          onContextLostChange={setContextLost}
          onFatalError={() => {
            setFatalError(true);
          }}
          handleOutRef={stageHandle}
          walksRef={walksRef}
          commandSeqRef={commandSeqRef}
        />
      ) : null}

      {contextLost && !fatalError ? (
        <div className="town-stage-status" role="status">
          <span className={typeClass('bodySmall')}>{TOWN_WORDING.stageRecovering}</span>
        </div>
      ) : null}

      {fatalError ? (
        <div className="town-stage-fallback" data-testid="town-stage-fallback">
          <p className={`${typeClass('bodyLarge')} town-stage-fallback__notice`} role="status">
            {TOWN_WORDING.stageUnavailableFallback}
          </p>
          <CourseText course={course} type="cardTitle" as="h2" className="town-stage-fallback__title">
            {roomName}
          </CourseText>
          <div className="town-stage-fallback__actions">
            {snapshot.actors
              .filter((actor) => actor.kind === 'npc')
              .map((npcActor) => {
                const npcName = pack.npcs[npcActor.id]?.name ?? npcActor.id;
                return (
                  <button
                    key={npcActor.id}
                    type="button"
                    className="noche-pressable town-fallback-button"
                    onClick={() => {
                      onTargetTap({ kind: 'actor', id: npcActor.id });
                    }}
                  >
                    <NocheIcon icon="me" size={18} />
                    <CourseText course={course} type="button">
                      {npcName}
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
                  key={area.id}
                  type="button"
                  className="noche-pressable town-fallback-button"
                  aria-label={TOWN_WORDING.tapObjectSemantic(label)}
                  onClick={() => {
                    onTargetTap({ kind: 'item', id: area.id });
                  }}
                >
                  <CourseText course={course} type="button">
                    {label}
                  </CourseText>
                </button>
              );
            })}

            {snapshot.items
              .filter(
                (item) =>
                  item.state !== 'hidden' &&
                  transientItemIds?.has(item.id) !== true &&
                  !(roomLayout?.touchAreas ?? []).some((area) => area.id === item.id),
              )
              .map((item) => {
                const label = TOWN_WORDING.itemFallbackLabel(item.id);
                return (
                  <button
                    key={item.id}
                    type="button"
                    className="noche-pressable town-fallback-button"
                    aria-label={TOWN_WORDING.tapObjectSemantic(label)}
                    onClick={() => {
                      onTargetTap({ kind: 'item', id: item.id });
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
                  : resolveRoomLabel(pack, door.targetRoomId, snapshot.buildingId);
              return (
                <button
                  key={door.id}
                  type="button"
                  className="noche-pressable town-fallback-button town-fallback-button--door"
                  onClick={() => {
                    onDoorwayArrive(door.id);
                  }}
                >
                  <NocheIcon icon="map" size={18} />
                  <span className={typeClass('button')}>
                    {TOWN_WORDING.returnDoorwaySemantic(destLabel)}
                  </span>
                </button>
              );
            })}
          </div>
        </div>
      ) : null}
    </div>
  );
}
