import {
  MOBILE_TOWN_STAGE_QUALITY,
  type TownPoint,
  type TownStageAssetResolver,
  type TownStageEvent,
  type TownStageViewport,
} from '@coqui/contracts';
import { NocheNextButton, NocheScreen, typeClass, useReducedMotion } from '@coqui/ui';
import { useTownStage } from '@coqui/wiring';
import { useEffect, useMemo, useRef, useState, useSyncExternalStore } from 'react';

import type { CoquiRun } from '../start/start.ts';
import { homeSnapshot, PLAYER_ID } from './town-snapshot.ts';
import { WORDS } from './wording.ts';

function useViewport(mount: HTMLElement | null): TownStageViewport | null {
  const [viewport, setViewport] = useState<TownStageViewport | null>(null);
  useEffect(() => {
    if (mount === null) return undefined;
    const read = () => {
      const { clientWidth: width, clientHeight: height } = mount;
      if (width > 0 && height > 0) {
        setViewport({ width, height, devicePixelRatio: window.devicePixelRatio });
      }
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

interface StageProps {
  readonly run: CoquiRun;
  readonly assets: TownStageAssetResolver;
  readonly active: boolean;
  readonly onFailed: () => void;
  readonly mount: HTMLElement;
  readonly viewport: TownStageViewport;
}

function Stage({ run, assets, active, onFailed, mount, viewport }: StageProps) {
  const { engine, extras } = run;
  const state = useSyncExternalStore(
    (changed) => engine.changes.subscribe(changed),
    () => engine.state,
  );
  const reducedMotion = useReducedMotion();
  // Where the player is, kept out of state: walking must not redraw the stage from the start.
  const player = useRef<{ room: string | null; at: TownPoint | null }>({ room: null, at: null });
  const walks = useRef(new Map<string, TownPoint>());
  const commands = useRef(0);

  const snapshot = useMemo(() => {
    const room = state.currentRoomId;
    if (player.current.room !== room) player.current = { room, at: null };
    return homeSnapshot({
      pack: extras.townPack,
      state,
      worldFlags: engine.exportSave().worldFlags,
      playerAt: player.current.at,
      reducedMotion,
    });
  }, [engine, extras.townPack, state, reducedMotion]);

  const options = useMemo(
    () => ({ initial: snapshot, viewport, quality: MOBILE_TOWN_STAGE_QUALITY, assets }),
    [snapshot, viewport, assets],
  );

  const onEvent = (event: TownStageEvent): void => {
    if (event.type === 'tap') {
      commands.current += 1;
      const requestId = `home-${String(commands.current)}`;
      if (event.target.kind === 'point') {
        walks.current.set(requestId, event.point);
        stage.send({ type: 'walkTo', requestId, actorId: PLAYER_ID, to: event.point });
      } else {
        stage.send({ type: 'pulse', requestId, target: event.target });
      }
    } else if (event.type === 'completed' || event.type === 'rejected') {
      const to = walks.current.get(event.requestId);
      if (to !== undefined && event.type === 'completed') player.current.at = to;
      walks.current.delete(event.requestId);
    } else if (event.type === 'error') {
      // A model that does not load is drawn as a plain shape; anything else leaves no picture.
      // A build without the starter pack has no models, so that is not worth a line each.
      if (event.code === 'assetLoadFailed') {
        if (__COQUI_MODELS__) console.warn(`town stage: ${event.detail}`);
        return;
      }
      console.warn(`town stage ${event.code}: ${event.detail}`);
      onFailed();
    }
  };

  const stage = useTownStage({
    mount,
    options,
    active,
    onEvent,
    onError: (error) => {
      console.warn('the town could not be drawn', error);
      onFailed();
    },
  });
  return null;
}

export interface TownHomeProps {
  readonly run: CoquiRun;
  readonly assets: TownStageAssetResolver;
  /** The Town is the screen shown. */
  readonly shown: boolean;
  /** The app is on screen. */
  readonly foreground: boolean;
}

/** Home: the live room, behind the tab bar. */
export function TownHome({ run, assets, shown, foreground }: TownHomeProps) {
  const [attempt, setAttempt] = useState(0);
  const [failedAttempt, setFailedAttempt] = useState<number | null>(null);
  const [mount, setMount] = useState<HTMLElement | null>(null);
  const viewport = useViewport(mount);
  const failed = failedAttempt === attempt;
  const unsaved = useSyncExternalStore(
    run.engine.saveFailed.subscribe,
    run.engine.saveFailed.get,
  );

  return (
    <div className="coqui-town" data-shown={shown ? 'true' : 'false'}>
      <div
        key={`mount-${String(attempt)}`}
        ref={setMount}
        className="coqui-stage"
        data-testid="town-stage"
      />
      {!failed && mount !== null && viewport !== null ? (
        <Stage
          key={`stage-${String(attempt)}`}
          run={run}
          assets={assets}
          active={shown && foreground}
          mount={mount}
          viewport={viewport}
          onFailed={() => {
            setFailedAttempt(attempt);
          }}
        />
      ) : null}
      {failed ? (
        <NocheScreen as="div" className="town-failed">
          <p className={typeClass('bodyLarge')} role="alert">
            {WORDS.townCouldNotLoad}
          </p>
          <NocheNextButton
            label={WORDS.tryAgain}
            onPress={() => {
              setAttempt(attempt + 1);
            }}
          />
        </NocheScreen>
      ) : null}
      {unsaved ? (
        <p className={`${typeClass('bodySmall')} town-unsaved`} role="status">
          {WORDS.saveFailed}
        </p>
      ) : null}
    </div>
  );
}
