import { checkAppCheck } from './app-check.ts';
import { closeCodeFor, mapPipelineReason, parseAuthMessage, type AuthMessage } from './auth-message.ts';
import { maxDurationSeconds } from './catalog.ts';
import type { StartedCall } from './call-types.ts';
import type { RelayContext } from './context.ts';
import { identifyCaller } from './credentials.ts';
import type { CallControl, CallSocket, PipelineHandle, TimerHandle } from './ports.ts';
import type { StartResult } from './quota.ts';
import { hashTicket, redactPath, ticketFromUrl } from './tickets.ts';
import { utcDay } from './wire.ts';

type Phase = 'awaiting_auth' | 'starting' | 'live' | 'ended';

interface PendingEnd {
  readonly reason: string;
  readonly code: number;
  readonly closeSocket: boolean;
}

type StartedLease = Extract<StartResult, { kind: 'ok' }>;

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
  let acquiring = false;
  let pending: PendingEnd | undefined;
  let callerId: string | undefined;
  let leaseId: string | undefined;
  let handle: PipelineHandle | undefined;
  let turns = 0;
  let confirmedExpiryMs = 0;
  const controller = new AbortController();
  const timers = new Map<string, TimerHandle>();

  // Installs the new timer before cancelling the old one; if scheduling fails the call ends.
  function arm(name: string, ms: number, fn: () => void): boolean {
    let created: TimerHandle;
    try {
      created = scheduler.setTimer(ms, () => {
        timers.delete(name);
        attempt(fn);
      });
    } catch {
      teardown('unavailable', 1011, true);
      return false;
    }
    const previous = timers.get(name);
    timers.set(name, created);
    if (previous !== undefined) attempt(() => { scheduler.clearTimer(previous); });
    return true;
  }

  function clearTimers(): void {
    for (const timer of timers.values()) attempt(() => { scheduler.clearTimer(timer); });
    timers.clear();
  }

  function settleAfterStop(promise: Promise<void>, settle: () => void): void {
    const box: { timer: TimerHandle | undefined; finished: boolean } = { timer: undefined, finished: false };
    const finish = (ok: boolean): void => {
      if (box.finished) return;
      box.finished = true;
      const timer = box.timer;
      if (timer !== undefined) attempt(() => { scheduler.clearTimer(timer); });
      if (ok) settle();
    };
    try {
      box.timer = scheduler.setTimer(limits.stopConfirmMs, () => {
        finish(false);
      });
    } catch {
      return;
    }
    promise.then(
      () => {
        finish(true);
      },
      () => {
        finish(false);
      },
    );
  }

  function teardown(reason: string, code: number, closeSocket: boolean): void {
    if (phase() === 'ended') return;
    if (acquiring) {
      pending ??= { reason, code, closeSocket };
      return;
    }
    const live = phase() === 'live';
    phaseValue = 'ended';
    clearTimers();
    attempt(() => {
      controller.abort();
    });
    const current = handle;
    let stopFailed = false;
    let stopPromise: Promise<void> | undefined;
    if (current !== undefined) {
      try {
        const result: unknown = current.stop(reason);
        if (result instanceof Promise) stopPromise = result as Promise<void>;
      } catch {
        stopFailed = true;
      }
    }
    if (closeSocket) attempt(() => { socket.close(code, reason); });
    attempt(() => {
      logger.event({
        event: live || current !== undefined ? 'call_ended' : 'call_refused',
        closeReason: reason,
        ...((live || current !== undefined) && callerId !== undefined ? { callerId } : {}),
      });
    });
    const id = leaseId;
    const caller = callerId;
    leaseId = undefined;
    if (id === undefined || caller === undefined || stopFailed) return;
    const settle = (): void => {
      const done = live ? quota.releaseLease(id, caller) : quota.abortStart(id, caller);
      done.catch(() => undefined);
    };
    if (stopPromise === undefined) settle();
    else settleAfterStop(stopPromise, settle);
  }

  function armHardStop(): boolean {
    const delay = Math.max(0, confirmedExpiryMs - limits.leaseSafetyMs - clock.now());
    return arm('hardStop', delay, () => {
      teardown('lease_unconfirmed', 1011, true);
    });
  }

  function armRenew(): boolean {
    return arm('renew', limits.leaseRenewMs, () => {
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
      if (!armHardStop()) return;
    } catch {
      if (phase() !== 'live') return;
    }
    armRenew();
  }

  function armCallTimers(call: StartedCall): void {
    const callMs = call.maxDurationSeconds * 1000;
    const goodbye = arm('goodbye', callMs, () => {
      socket.send(JSON.stringify({ type: 'goodbye' }));
    });
    if (!goodbye) return;
    const end = arm('end', callMs + limits.goodbyeSeconds * 1000, () => {
      teardown('time_limit', 1000, true);
    });
    if (end && armHardStop()) armRenew();
  }

  async function confirm(call: StartedCall): Promise<void> {
    const id = leaseId;
    const caller = callerId;
    if (id === undefined || caller === undefined) return;
    let result;
    try {
      result = await quota.confirmStart(id, caller);
    } catch {
      teardown('unavailable', 1011, true);
      return;
    }
    if (phase() !== 'live') return;
    if (result.kind === 'lost') {
      teardown('lease_lost', 1011, true);
      return;
    }
    if (result.kind === 'day_changed' || utcDay(clock.now()) !== result.day) {
      teardown('day_changed', closeCodeFor('day_changed'), true);
      return;
    }
    armCallTimers(call);
  }

  function startPipeline(call: StartedCall): void {
    const control: CallControl = {
      signal: controller.signal,
      recordTurn: (): void => {
        if (phase() === 'ended') return;
        turns += 1;
        if (turns > limits.maxTurns) teardown('turn_limit', 1000, true);
      },
      end: (reason: string): void => {
        const mapped = mapPipelineReason(reason);
        teardown(mapped, closeCodeFor(mapped), true);
      },
    };
    let started: PipelineHandle | undefined;
    acquiring = true;
    try {
      started = deps.pipeline.start(call, control);
    } catch {
      started = undefined;
    }
    acquiring = false;
    handle = started;
    if (started === undefined) {
      teardown('pipeline_error', 1011, true);
      return;
    }
    if (pending !== undefined) {
      const end = pending;
      pending = undefined;
      teardown(end.reason, end.code, end.closeSocket);
      return;
    }
    if (!attempt(() => { socket.send(JSON.stringify({ type: 'ready', maxDurationSeconds: call.maxDurationSeconds })); })) {
      teardown('unavailable', 1011, true);
      return;
    }
    if (phase() === 'ended') return;
    phaseValue = 'live';
    const authTimer = timers.get('auth');
    if (authTimer !== undefined) attempt(() => { scheduler.clearTimer(authTimer); });
    timers.delete('auth');
    logger.event({ event: 'call_started', callerId: call.callerId });
    void confirm(call);
  }

  function stale(result: StartedLease): boolean {
    const now = clock.now();
    return (
      now >= result.reservation.expiresAtMs ||
      now >= result.leaseExpiresAtMs - limits.leaseSafetyMs ||
      utcDay(now) !== result.day
    );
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
    if (stale(result)) {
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
  if (!arm('auth', limits.authTimeoutMs, () => {
    teardown('auth_timeout', 4401, true);
  })) return;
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
