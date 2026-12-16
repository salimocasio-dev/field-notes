// Gate C: the audio and microphone torture test, run through the one coordinator. The package's
// tests run it on fakes; the app host can run the same function on a phone.
//
// One cycle: a clip; a listening turn; a capture opened and stopped; the offline voice; a clip
// interrupted while it plays; resume; a clip. After each of the two mic uses a clip is played at
// once, and the time from the release to that clip's start is the recovery.
import type { AudioCoordinator } from './coordinator';
import { speechErrorKindOf } from './speech-errors';
import { deferred } from './timers';

export interface GateCOptions {
  /** Default 20. */
  readonly cycles?: number;
  readonly clipId: string;
  readonly locale: string;
  readonly now?: () => number;
  readonly wait?: (ms: number) => Promise<void>;
  /** What the offline voice says. Digits by default: no language's words are in the code. */
  readonly phrase?: string;
  /** Default 1500. */
  readonly listenLimitMs?: number;
  /** How long each capture stays open. Default 200. */
  readonly captureMs?: number;
}

export interface GateCReport {
  readonly cycles: number;
  /** The most mic tracks found live after any cycle. */
  readonly leakedMicTracks: number;
  readonly permissionPrompts: number;
  /** The longest time from a mic release to the next clip's start. */
  readonly maxRecoveryMs: number;
  readonly staleDropped: number;
  /** Empty when the gate passes. */
  readonly failures: readonly string[];
}

const RECOVERY_LIMIT_MS = 1000;

export async function runGateCTorture(
  coordinator: AudioCoordinator,
  options: GateCOptions,
): Promise<GateCReport> {
  const cycles = options.cycles ?? 20;
  const { clipId, locale } = options;
  const now = options.now ?? (() => performance.now());
  const wait =
    options.wait ?? ((ms) => new Promise<void>((resolve) => void setTimeout(resolve, ms)));
  const before = coordinator.stats;
  const failures: string[] = [];
  let maxRecoveryMs = 0;
  let leakedMicTracks = 0;

  for (let cycle = 1; cycle <= cycles; cycle++) {
    const fail = (what: string): void => {
      failures.push(`cycle ${String(cycle)}: ${what}`);
    };
    const play = async (what: string): Promise<void> => {
      if (!(await coordinator.clips.play(clipId))) fail(what);
    };
    const recover = async (released: number, after: string): Promise<void> => {
      let startedAt: number | null = null;
      const off = coordinator.onClipStart(() => {
        startedAt ??= now();
      });
      await play(`the clip after ${after} did not play`);
      off();
      // read through a function: the listener set it, which the compiler cannot see
      const at = ((): number | null => startedAt)();
      if (at === null) fail(`the clip after ${after} never started`);
      else maxRecoveryMs = Math.max(maxRecoveryMs, at - released);
    };

    await play('the clip did not play');

    const turn = coordinator.speech.listen({
      locale,
      limitMs: options.listenLimitMs ?? 1500,
    });
    const heard = await turn.result;
    const kind = speechErrorKindOf(heard);
    if (kind !== 'none' && kind !== 'noSpeech') fail(`listening ended with ${kind}`);
    await recover(now(), 'listening');

    const capture = await coordinator.mic.start();
    if (capture.ok) {
      await wait(options.captureMs ?? 200);
      const released = now();
      await capture.stop();
      await recover(released, 'capture');
    } else {
      fail(`capture failed with ${capture.error}`);
    }

    if (!(await coordinator.voice.speak(options.phrase ?? '1 2 3', locale))) {
      fail('the offline voice did not speak');
    }

    const started = deferred<undefined>();
    const off = coordinator.onClipStart(() => {
      started.resolve(undefined);
    });
    const playing = coordinator.clips.play(clipId);
    await Promise.race([started.promise, playing]);
    off();
    coordinator.interrupt();
    if (await playing) fail('the interrupted clip reported as played');
    coordinator.resume();

    await play('the clip after the interruption did not play');

    leakedMicTracks = Math.max(leakedMicTracks, coordinator.stats.liveMicTracks);
  }

  const after = coordinator.stats;
  const permissionPrompts = after.permissionRequests - before.permissionRequests;
  if (leakedMicTracks > 0) failures.push(`${String(leakedMicTracks)} mic tracks left live`);
  if (permissionPrompts > 1) failures.push(`asked for permission ${String(permissionPrompts)} times`);
  if (maxRecoveryMs > RECOVERY_LIMIT_MS) {
    failures.push(`recovery took ${String(Math.round(maxRecoveryMs))} ms`);
  }
  return {
    cycles,
    leakedMicTracks,
    permissionPrompts,
    maxRecoveryMs,
    staleDropped: after.staleDropped - before.staleDropped,
    failures,
  };
}
