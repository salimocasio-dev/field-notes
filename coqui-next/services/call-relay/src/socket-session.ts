import { checkAppCheck } from './app-check.ts';
import { maxDurationSeconds } from './catalog.ts';
import type { RelayContext } from './context.ts';
import { identifyCaller } from './credentials.ts';
import type { CallSocket, PipelineHandle, TimerHandle } from './ports.ts';
import type { StartedCall } from './call-types.ts';
import { hashTicket, redactPath, ticketFromUrl } from './tickets.ts';

interface AuthMessage {
  readonly credential: string;
  readonly appCheck: string;
}

const LEASE_REASONS: readonly string[] = ['lease_lost', 'lease_unconfirmed'];

function parseAuthMessage(text: string): AuthMessage | null {
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch {
    return null;
  }
  if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) return null;
  const record = parsed as Record<string, unknown>;
  const keys = Object.keys(record).sort().join(',');
  if (keys !== 'appCheck,credential,type' || record['type'] !== 'auth') return null;
  const { credential, appCheck } = record;
  if (typeof credential !== 'string' || typeof appCheck !== 'string') return null;
  if (credential === '' || appCheck === '') return null;
  return { credential, appCheck };
}

export function openCallSocket(requestUrl: string, socket: CallSocket, ctx: RelayContext): void {
  const { deps, config, quota, catalog } = ctx;
  const { scheduler, clock, logger } = deps;
  const limits = config.limits;
  logger.event({ event: 'call_ws_open', path: redactPath(requestUrl) });

  let closed = false;
  const isClosed = (): boolean => closed;
  let authBegun = false;
  let started = false;
  let callerId: string | undefined;
  let leaseId: string | undefined;
  let handle: PipelineHandle | undefined;
  let turns = 0;
  let confirmedExpiryMs = 0;
  const timers: {
    auth: TimerHandle | undefined;
    renew: TimerHandle | undefined;
    hardStop: TimerHandle | undefined;
    goodbye: TimerHandle | undefined;
    end: TimerHandle | undefined;
  } = { auth: undefined, renew: undefined, hardStop: undefined, goodbye: undefined, end: undefined };

  function clearTimers(): void {
    for (const key of ['auth', 'renew', 'hardStop', 'goodbye', 'end'] as const) {
      const timer = timers[key];
      if (timer !== undefined) scheduler.clearTimer(timer);
      timers[key] = undefined;
    }
  }

  function release(): void {
    if (leaseId === undefined || callerId === undefined) return;
    const id = leaseId;
    const caller = callerId;
    leaseId = undefined;
    quota.releaseLease(id, caller, clock.now()).catch(() => undefined);
  }

  function refuse(code: number, reason: string): void {
    if (isClosed()) return;
    closed = true;
    clearTimers();
    socket.close(code, reason);
    logger.event({ event: 'call_refused', closeReason: reason });
  }

  function end(reason: string, closeSocket: boolean): void {
    if (isClosed()) return;
    closed = true;
    clearTimers();
    handle?.stop(reason);
    if (closeSocket) socket.close(LEASE_REASONS.includes(reason) ? 1011 : 1000, reason);
    release();
    logger.event({
      event: 'call_ended',
      closeReason: reason,
      ...(callerId === undefined ? {} : { callerId }),
    });
  }

  function armHardStop(): void {
    if (timers.hardStop !== undefined) scheduler.clearTimer(timers.hardStop);
    const delay = Math.max(0, confirmedExpiryMs - limits.leaseSafetyMs - clock.now());
    timers.hardStop = scheduler.setTimer(delay, () => {
      end('lease_unconfirmed', true);
    });
  }

  function armRenew(): void {
    timers.renew = scheduler.setTimer(limits.leaseRenewMs, () => {
      void renew();
    });
  }

  async function renew(): Promise<void> {
    if (isClosed() || leaseId === undefined || callerId === undefined) return;
    try {
      const result = await quota.renewLease(leaseId, callerId, clock.now());
      if (isClosed()) return;
      if (result.kind === 'lost') {
        end('lease_lost', true);
        return;
      }
      confirmedExpiryMs = result.expiresAtMs;
      armHardStop();
    } catch {
      if (isClosed()) return;
    }
    armRenew();
  }

  function startedCall(call: StartedCall): void {
    const control = {
      recordTurn: (): void => {
        if (isClosed()) return;
        turns += 1;
        if (turns > limits.maxTurns) end('turn_limit', true);
      },
      end: (reason: string): void => {
        end(reason, true);
      },
    };
    handle = deps.pipeline.start(call, control);
    started = true;
    socket.send(JSON.stringify({ type: 'ready', maxDurationSeconds: call.maxDurationSeconds }));
    logger.event({ event: 'call_started', callerId: call.callerId });
    const callMs = call.maxDurationSeconds * 1000;
    timers.goodbye = scheduler.setTimer(callMs, () => {
      if (!isClosed()) socket.send(JSON.stringify({ type: 'goodbye' }));
    });
    timers.end = scheduler.setTimer(callMs + limits.goodbyeSeconds * 1000, () => {
      end('time_limit', true);
    });
    armHardStop();
    armRenew();
  }

  async function authenticate(ticket: string, message: AuthMessage): Promise<void> {
    const caller = await identifyCaller(message.credential, deps, config, clock.now());
    if (isClosed()) return;
    if (caller.kind === 'invalid') {
      refuse(4401, 'auth_failed');
      return;
    }
    const appCheck = await checkAppCheck(message.appCheck, null, deps, config);
    if (isClosed()) return;
    if (appCheck.kind !== 'ok') {
      refuse(4401, 'auth_failed');
      return;
    }
    const result = await quota.startCall(await hashTicket(ticket), caller.callerId, appCheck.appId, clock.now());
    if (result.kind !== 'ok') {
      if (!isClosed()) refuse(4403, 'ticket_refused');
      return;
    }
    callerId = caller.callerId;
    leaseId = result.leaseId;
    if (isClosed()) {
      release();
      return;
    }
    const spec = catalog.find(result.reservation.language, result.reservation.placeId, result.reservation.callId);
    if (spec === null) {
      end('unavailable', true);
      return;
    }
    confirmedExpiryMs = result.leaseExpiresAtMs;
    if (timers.auth !== undefined) scheduler.clearTimer(timers.auth);
    timers.auth = undefined;
    startedCall({
      callerId: caller.callerId,
      appId: appCheck.appId,
      language: spec.language,
      placeId: spec.placeId,
      callId: spec.callId,
      job: spec.job,
      opening: spec.opening,
      wordsOpen: result.reservation.wordsOpen,
      wordsHeard: result.reservation.wordsHeard,
      maxDurationSeconds: maxDurationSeconds(spec, limits),
    });
  }

  const ticket = ticketFromUrl(requestUrl);
  if (ticket === null) {
    refuse(4400, 'bad_ticket');
    return;
  }
  timers.auth = scheduler.setTimer(limits.authTimeoutMs, () => {
    refuse(4401, 'auth_timeout');
  });
  socket.onClose(() => {
    if (started) end('client_closed', false);
    else if (!isClosed()) {
      closed = true;
      clearTimers();
      release();
    }
  });
  socket.onMessage((text) => {
    if (isClosed() || started) return;
    if (authBegun) {
      refuse(4401, 'auth_failed');
      return;
    }
    authBegun = true;
    const message = parseAuthMessage(text);
    if (message === null) {
      refuse(4401, 'auth_failed');
      return;
    }
    authenticate(ticket, message).catch(() => {
      if (isClosed()) return;
      if (started) {
        end('unavailable', true);
        return;
      }
      refuse(1011, 'unavailable');
    });
  });
}
