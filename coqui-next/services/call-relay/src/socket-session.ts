import { checkAppCheck } from './app-check.ts';
import { closeCodeFor, mapPipelineReason, parseAuthMessage, type AuthMessage } from './auth-message.ts';
import { maxDurationSeconds } from './catalog.ts';
import type { StartedCall } from './call-types.ts';
import type { RelayContext } from './context.ts';
import { identifyCaller } from './credentials.ts';
import type { CallSocket, PipelineHandle, TimerHandle } from './ports.ts';
import { hashTicket, redactPath, ticketFromUrl } from './tickets.ts';

type Phase = 'awaiting_auth' | 'starting' | 'live' | 'ended';

function attempt(fn: () => void): boolean {
  try {
    fn();
    return true;
  } catch {
    return false;
  }
}

export function openCallSocket(requestUrl: string, socket: CallSocket, ctx: RelayContext): void {
  const { deps, config, quota, catalog } = ctx;
  const { scheduler, clock, logger } = deps;
  const limits = config.limits;
  logger.event({ event: 'call_ws_open', path: redactPath(requestUrl) });

  let phaseValue: Phase = 'awaiting_auth';
  const phase = (): Phase => phaseValue;
  let callerId: string | undefined;
  let leaseId: string | undefined;
  let handle: PipelineHandle | undefined;
  let pendingEnd: string | undefined;
  let turns = 0;
  let confirmedExpiryMs = 0;
  const timers = new Map<string, TimerHandle>();

  function arm(name: string, ms: number, fn: () => void): void {
    const previous = timers.get(name);
    if (previous !== undefined) attempt(() => { scheduler.clearTimer(previous); });
    timers.set(
      name,
      scheduler.setTimer(ms, () => {
        timers.delete(name);
        attempt(fn);
      }),
    );
  }

  function disarm(name: string): void {
    const timer = timers.get(name);
    if (timer !== undefined) attempt(() => { scheduler.clearTimer(timer); });
    timers.delete(name);
  }

  function clearTimers(): void {
    for (const name of [...timers.keys()]) disarm(name);
  }

  function teardown(reason: string, code: number, closeSocket: boolean): void {
    if (phase() === 'ended') return;
    const live = phase() === 'live';
    phaseValue = 'ended';
    clearTimers();
    const current = handle;
    const stopped = current === undefined ? true : attempt(() => { current.stop(reason); });
    if (closeSocket) attempt(() => { socket.close(code, reason); });
    const started = live || current !== undefined;
    attempt(() => {
      logger.event({
        event: started ? 'call_ended' : 'call_refused',
        closeReason: reason,
        ...(started && callerId !== undefined ? { callerId } : {}),
      });
    });
    const id = leaseId;
    const caller = callerId;
    if (id !== undefined && caller !== undefined && stopped) {
      leaseId = undefined;
      const done = live ? quota.releaseLease(id, caller) : quota.abortStart(id, caller);
      done.catch(() => undefined);
    }
  }

  function armHardStop(): void {
    const delay = Math.max(0, confirmedExpiryMs - limits.leaseSafetyMs - clock.now());
    arm('hardStop', delay, () => {
      teardown('lease_unconfirmed', 1011, true);
    });
  }

  function armRenew(): void {
    arm('renew', limits.leaseRenewMs, () => {
      void renew();
    });
  }

  async function renew(): Promise<void> {
    const id = leaseId;
    const caller = callerId;
    if (phase() !== 'live' || id === undefined || caller === undefined) return;
    try {
      const result = await quota.renewLease(id, caller);
      if (phase() !== 'live') return;
      if (result.kind === 'lost') {
        teardown('lease_lost', 1011, true);
        return;
      }
      confirmedExpiryMs = result.expiresAtMs;
      armHardStop();
    } catch {
      if (phase() !== 'live') return;
    }
    armRenew();
  }

  function endFromPipeline(reason: string): void {
    const mapped = mapPipelineReason(reason);
    if (phase() === 'starting') {
      pendingEnd ??= mapped;
      return;
    }
    teardown(mapped, closeCodeFor(mapped), true);
  }

  function goLive(call: StartedCall): void {
    phaseValue = 'live';
    disarm('auth');
    socket.send(JSON.stringify({ type: 'ready', maxDurationSeconds: call.maxDurationSeconds }));
    logger.event({ event: 'call_started', callerId: call.callerId });
    const callMs = call.maxDurationSeconds * 1000;
    arm('goodbye', callMs, () => {
      socket.send(JSON.stringify({ type: 'goodbye' }));
    });
    arm('end', callMs + limits.goodbyeSeconds * 1000, () => {
      teardown('time_limit', 1000, true);
    });
    armHardStop();
    armRenew();
  }

  function startPipeline(call: StartedCall): void {
    const control = {
      recordTurn: (): void => {
        if (phase() === 'ended') return;
        turns += 1;
        if (turns > limits.maxTurns) endFromPipelineLimit();
      },
      end: endFromPipeline,
    };
    let started: PipelineHandle;
    try {
      started = deps.pipeline.start(call, control);
    } catch {
      teardown('pipeline_error', 1011, true);
      return;
    }
    handle = started;
    if (pendingEnd !== undefined) {
      teardown(pendingEnd, closeCodeFor(pendingEnd), true);
      return;
    }
    if (!attempt(() => { goLive(call); })) teardown('unavailable', 1011, true);
  }

  function endFromPipelineLimit(): void {
    if (phase() === 'starting') pendingEnd ??= 'turn_limit';
    else teardown('turn_limit', 1000, true);
  }

  async function authenticate(ticket: string, message: AuthMessage): Promise<void> {
    const caller = await identifyCaller(message.credential, deps, config, clock.now());
    if (phase() === 'ended') return;
    if (caller.kind === 'invalid') {
      teardown('auth_failed', 4401, true);
      return;
    }
    const appCheck = await checkAppCheck(message.appCheck, null, deps, config);
    if (phase() === 'ended') return;
    if (appCheck.kind !== 'ok') {
      teardown('auth_failed', 4401, true);
      return;
    }
    callerId = caller.callerId;
    const result = await quota.startCall(await hashTicket(ticket), caller.callerId, appCheck.appId);
    if (phase() === 'ended') {
      if (result.kind === 'ok') quota.abortStart(result.leaseId, caller.callerId).catch(() => undefined);
      return;
    }
    if (result.kind !== 'ok') {
      teardown('ticket_refused', 4403, true);
      return;
    }
    leaseId = result.leaseId;
    if (clock.now() >= result.leaseExpiresAtMs - limits.leaseSafetyMs) {
      teardown('ticket_refused', 4403, true);
      return;
    }
    const { reservation } = result;
    const spec = catalog.find(reservation.language, reservation.placeId, reservation.callId);
    if (spec === null) {
      teardown('unavailable', 1011, true);
      return;
    }
    confirmedExpiryMs = result.leaseExpiresAtMs;
    startPipeline({
      callerId: caller.callerId,
      appId: appCheck.appId,
      language: spec.language,
      placeId: spec.placeId,
      callId: spec.callId,
      job: spec.job,
      opening: spec.opening,
      wordsOpen: reservation.wordsOpen,
      wordsHeard: reservation.wordsHeard,
      maxDurationSeconds: maxDurationSeconds(spec, limits),
    });
  }

  const ticket = ticketFromUrl(requestUrl);
  if (ticket === null) {
    teardown('bad_ticket', 4400, true);
    return;
  }
  arm('auth', limits.authTimeoutMs, () => {
    teardown('auth_timeout', 4401, true);
  });
  socket.onClose(() => {
    teardown('client_closed', 1000, false);
  });
  socket.onMessage((text) => {
    if (phase() === 'starting') {
      teardown('auth_failed', 4401, true);
      return;
    }
    if (phase() !== 'awaiting_auth') return;
    phaseValue = 'starting';
    const message = parseAuthMessage(text, limits.maxAuthMessageChars);
    if (message === null) {
      teardown('auth_failed', 4401, true);
      return;
    }
    authenticate(ticket, message).catch(() => {
      if (phase() === 'ended') return;
      teardown('unavailable', 1011, true);
    });
  });
}
