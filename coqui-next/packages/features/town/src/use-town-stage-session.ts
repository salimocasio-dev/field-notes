import {
  createTownActionLedger,
  supportsTownStageActions,
  type TownActionEvent,
  type TownActionLedger,
  type TownActionRequest,
  type TownActionSupport,
  type TownStage,
  type TownStageActions,
  type TownStageCommand,
  type TownStageEvent,
  type TownStageOptions,
  type TownStageViewport,
} from '@coqui/contracts';
import { useTownStageFactory } from '@coqui/wiring';
import { useLayoutEffect, useMemo, useRef } from 'react';

export interface UseTownStageSessionProps {
  readonly mount: HTMLElement | null;
  readonly options: TownStageOptions;
  readonly active: boolean;
  readonly onEvent: (event: TownStageEvent) => void;
  readonly onActionEvent?: ((event: TownActionEvent) => void) | undefined;
  /**
   * A stage is up and takes commands, with the scene `sceneId` drawn (the one it was made with).
   * Called again for every stage made after it.
   */
  readonly onAttached?: ((sceneId: string) => void) | undefined;
  readonly onError: (error: unknown) => void;
  /**
   * Whether the Family House porch window's shutters are open, for a stage that has shutters to
   * work. Null leaves them to the stage (it opens them when someone is at the window).
   */
  readonly shuttersOpen?: boolean | null | undefined;
}

/** A stage whose porch window shutters can be opened and closed (the 3D stage). */
interface StageWithShutters {
  setShuttersOpen(open: boolean): void;
}

function hasShutters(stage: object): stage is StageWithShutters {
  return typeof (stage as { readonly setShuttersOpen?: unknown }).setShuttersOpen === 'function';
}

export interface TownStageSessionHandle {
  send(command: TownStageCommand): boolean;
  actionSupport(): TownActionSupport | null;
  startAction(request: TownActionRequest): boolean;
  releaseAction(actionId: string): boolean;
  cancelAction(actionId: string): boolean;
  cancelAllActions(): void;
}

interface Attachment {
  readonly stage: TownStage;
  readonly actions: TownStageActions | null;
  readonly ledger: TownActionLedger | null;
  update(): void;
}

function sameViewport(left: TownStageViewport, right: TownStageViewport): boolean {
  return (
    Object.is(left.width, right.width) &&
    Object.is(left.height, right.height) &&
    Object.is(left.devicePixelRatio, right.devicePixelRatio)
  );
}

/**
 * Local session hook mirroring `@coqui/wiring`'s `useTownStage` while also attaching an optional
 * `TownStageActions` capability guarded by `supportsTownStageActions` and `TownActionLedger`.
 */
export function useTownStageSession(props: UseTownStageSessionProps): TownStageSessionHandle {
  const factory = useTownStageFactory();
  const latest = useRef(props);
  const attachment = useRef<Attachment | null>(null);
  const { mount, options } = props;
  const {
    assets,
    quality: { maxPixelRatio, shadows, floatEnvironmentMaps },
  } = options;

  useLayoutEffect(() => {
    latest.current = props;
  });

  useLayoutEffect(() => {
    if (mount === null) return;

    const host = mount;
    const initial = latest.current.options;
    let closed = false;
    let stage: TownStage | undefined;
    let ledger: TownActionLedger | null = null;
    let unsubscribe: (() => void) | undefined;
    let unsubscribeActions: (() => void) | undefined;

    function isClosed(): boolean {
      return closed;
    }

    function close(): void {
      if (closed) return;
      closed = true;
      if (attachment.current?.stage === stage) attachment.current = null;
      try {
        unsubscribeActions?.();
      } finally {
        try {
          unsubscribe?.();
        } finally {
          const syntheticEnded = ledger?.endAll('disposed', null) ?? [];
          for (const event of syntheticEnded) {
            latest.current.onActionEvent?.(event);
          }
          stage?.dispose();
        }
      }
    }

    function fail(error: unknown): void {
      if (closed) return;
      try {
        close();
      } catch (cleanupError) {
        error = new AggregateError([error, cleanupError], 'Town stage setup or update failed.');
      }
      latest.current.onError(error);
    }

    async function connect(): Promise<void> {
      try {
        const created = await factory.create(host, initial);
        if (isClosed()) {
          created.dispose();
          return;
        }

        stage = created;
        // The stage forgets what it was told about the shutters each time it draws a scene, so it
        // is told again whenever it has drawn one, and whenever the story opens or closes them.
        const shutters = hasShutters(created) ? created : null;
        let shuttersTold: boolean | null = null;
        const syncShutters = (again: boolean): void => {
          const wanted = latest.current.shuttersOpen ?? null;
          if (shutters === null || wanted === null) {
            shuttersTold = null;
            return;
          }
          if (!again && wanted === shuttersTold) return;
          shuttersTold = wanted;
          shutters.setShuttersOpen(wanted);
        };
        const stop = stage.subscribe((event) => {
          if (closed) return;
          if (event.type === 'ready' || event.type === 'contextRestored') syncShutters(true);
          latest.current.onEvent(event);
        });
        if (isClosed()) {
          stop();
          return;
        }
        unsubscribe = stop;

        let actions: TownStageActions | null = null;
        if (supportsTownStageActions(created)) {
          actions = created;
          const actionLedger = createTownActionLedger();
          ledger = actionLedger;
          const stopActions = created.subscribeActions((event) => {
            if (!closed && actionLedger.admit(event).admitted) {
              latest.current.onActionEvent?.(event);
            }
          });
          if (isClosed()) {
            stopActions();
            return;
          }
          unsubscribeActions = stopActions;
        }

        let snapshot = initial.initial;
        let viewport = initial.viewport;
        let active: boolean | undefined;

        const update = () => {
          try {
            const nextSnapshot = latest.current.options.initial;
            if (!closed && nextSnapshot !== snapshot) {
              snapshot = nextSnapshot;
              created.apply(snapshot);
            }
            const nextViewport = latest.current.options.viewport;
            if (!closed && !sameViewport(viewport, nextViewport)) {
              viewport = nextViewport;
              created.resize(viewport);
            }
            const nextActive = latest.current.active;
            if (!closed && active !== nextActive) {
              active = nextActive;
              created.setActive(active);
            }
            if (!closed) syncShutters(false);
          } catch (error) {
            fail(error);
          }
        };

        attachment.current = { stage, actions, ledger, update };
        update();
        if (!isClosed()) latest.current.onAttached?.(initial.initial.sceneId);
      } catch (error) {
        fail(error);
      }
    }

    void connect();
    return close;
  }, [mount, factory, assets, maxPixelRatio, shadows, floatEnvironmentMaps]);

  useLayoutEffect(() => {
    attachment.current?.update();
  });

  return useMemo<TownStageSessionHandle>(
    () => ({
      send(command) {
        const current = attachment.current;
        if (current === null) return false;
        current.stage.send(command);
        return true;
      },
      actionSupport() {
        return attachment.current?.actions?.townActionSupport ?? null;
      },
      startAction(request) {
        const current = attachment.current;
        if (current === null || current.actions === null || current.ledger === null) {
          return false;
        }
        if (current.ledger.open(request) !== 'opened') return false;
        current.actions.startAction(request);
        return true;
      },
      releaseAction(actionId) {
        const current = attachment.current;
        if (current === null || current.actions === null || current.ledger === null) {
          return false;
        }
        const status = current.ledger.status(actionId);
        if (status !== 'running' && status !== 'holding') return false;
        current.actions.releaseAction(actionId);
        return true;
      },
      cancelAction(actionId) {
        const current = attachment.current;
        if (current === null || current.actions === null || current.ledger === null) {
          return false;
        }
        const status = current.ledger.status(actionId);
        if (status !== 'requested' && status !== 'running' && status !== 'holding') {
          return false;
        }
        current.actions.cancelAction(actionId);
        return true;
      },
      cancelAllActions() {
        const current = attachment.current;
        if (current === null || current.actions === null || current.ledger === null) return;
        for (const actionId of current.ledger.active()) {
          current.actions.cancelAction(actionId);
        }
      },
    }),
    [],
  );
}
