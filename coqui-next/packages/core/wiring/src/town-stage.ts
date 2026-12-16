import type {
  TownStage,
  TownStageCommand,
  TownStageEvent,
  TownStageOptions,
  TownStageViewport,
} from "@coqui/contracts";
import { useLayoutEffect, useMemo, useRef } from "react";
import { useTownStageFactory } from "./provider.tsx";

export interface UseTownStageProps {
  readonly mount: HTMLElement | null;
  readonly options: TownStageOptions;
  readonly active: boolean;
  readonly onEvent: (event: TownStageEvent) => void;
  readonly onError: (error: unknown) => void;
}

export interface TownStageHandle {
  /** Returns false while there is no attached stage. Commands are never queued. */
  send(command: TownStageCommand): boolean;
}

interface Attachment {
  readonly stage: TownStage;
  update(): void;
}

function sameViewport(left: TownStageViewport, right: TownStageViewport): boolean {
  return (
    Object.is(left.width, right.width) &&
    Object.is(left.height, right.height) &&
    Object.is(left.devicePixelRatio, right.devicePixelRatio)
  );
}

/** Owns the renderer instance for one mounted host. */
export function useTownStage(props: UseTownStageProps): TownStageHandle {
  const factory = useTownStageFactory();
  const latest = useRef(props);
  const attachment = useRef<Attachment | null>(null);
  const { mount, options } = props;
  const { assets, quality: { maxPixelRatio, shadows, floatEnvironmentMaps } } = options;

  // Publish props at commit so an abandoned render cannot change a live stage or callback.
  useLayoutEffect(() => {
    latest.current = props;
  });

  useLayoutEffect(() => {
    if (mount === null) return;

    const host = mount;
    const initial = latest.current.options;
    let closed = false;
    let stage: TownStage | undefined;
    let unsubscribe: (() => void) | undefined;

    function isClosed(): boolean {
      return closed;
    }

    function close(): void {
      if (closed) return;
      closed = true;
      if (attachment.current?.stage === stage) attachment.current = null;
      try {
        unsubscribe?.();
      } finally {
        stage?.dispose();
      }
    }

    function fail(error: unknown): void {
      if (closed) return;
      try {
        close();
      } catch (cleanupError) {
        error = new AggregateError([error, cleanupError], "Town stage setup or update failed.");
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
        const stop = stage.subscribe((event) => {
          if (!closed) latest.current.onEvent(event);
        });
        // A synchronous event can cause the host to unmount during subscription.
        if (isClosed()) {
          stop();
          return;
        }
        unsubscribe = stop;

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
          } catch (error) {
            fail(error);
          }
        };

        attachment.current = { stage, update };
        update();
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

  return useMemo<TownStageHandle>(() => ({
    send(command) {
      const current = attachment.current;
      if (current === null) return false;
      current.stage.send(command);
      return true;
    },
  }), []);
}
