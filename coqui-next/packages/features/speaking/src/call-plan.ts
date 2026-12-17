import type { AppNavigator, AppRoute, Clock, ProgressStore } from '@coqui/contracts';
import type { CallSession } from './call-contracts.ts';

export type CallRoute = Extract<AppRoute, { readonly type: 'callRoute' }>;

export const CALL_PLAN_MINIMUM = 20;
export const SPEAKING_UNLOCKED_KEY = 'speakingUnlocked';

const CHECK_SKILLS = ['reading', 'listening', 'writing', 'speaking'] as const;
const VALID_CHECK_STAGES = new Set(['a1', 'a2', 'b1', 'b2', 'c1', 'c2']);

/** Snapshot of unlocked speaking progress and due review words (`call_plan.dart`: `CallPlan`). */
export interface CallPlan {
  readonly speaking: ReadonlySet<string>;
  readonly listeningCount: number;
  readonly mouth: ReadonlySet<string>;
  readonly ear: ReadonlySet<string>;
  readonly open: boolean;
  readonly review: readonly string[];
}

function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function readSkillLevel(entry: unknown): string | null {
  if (!isRecord(entry)) return null;
  const level = entry['level'];
  return typeof level === 'string' ? level.trim().toLowerCase() : null;
}

function isPlacedBySkillChecks(progress: ProgressStore): boolean | null {
  const raw: unknown = Reflect.get(progress, 'skillCheckResults');
  if (raw === undefined || raw === null) return null;

  if (raw instanceof Map) {
    if (raw.size === 0) return null;
    return CHECK_SKILLS.every((skill) => {
      const level = readSkillLevel(raw.get(skill));
      return level !== null && VALID_CHECK_STAGES.has(level);
    });
  }

  if (isRecord(raw)) {
    const keys = Object.keys(raw);
    if (keys.length === 0) return null;
    return CHECK_SKILLS.every((skill) => {
      const level = readSkillLevel(raw[skill]);
      return level !== null && VALID_CHECK_STAGES.has(level);
    });
  }

  return null;
}

function isPlacedByLevelResult(progress: ProgressStore): boolean {
  const level = progress.levelResult;
  if (level === null || !Array.isArray(level['log'])) return false;
  const cefr = level['cefr'];
  return typeof cefr === 'string' && VALID_CHECK_STAGES.has(cefr.trim().toLowerCase());
}

export interface ReadCallPlanOptions {
  /** Persists `speakingUnlocked` when true. Keep false during render. */
  readonly remember?: boolean;
}

/** Persists the speaking unlock flag once earned so an ear lapse does not re-lock Hablar. */
export function rememberSpeakingUnlocked(progress: ProgressStore, plan: CallPlan): void {
  if (plan.open && progress.setting(SPEAKING_UNLOCKED_KEY) !== true) {
    progress.setSetting(SPEAKING_UNLOCKED_KEY, true);
  }
}

/** Reads speaking unlock state and due words from `progress` (`CallPlan.read`). */
export function readCallPlan(
  progress: ProgressStore,
  options: ReadCallPlanOptions = {},
): CallPlan {
  const speaking = new Set<string>();
  let listeningCount = 0;
  for (const record of progress.words) {
    if (progress.openForSpeaking(record.w)) speaking.add(record.w);
    if (record.ear.etapa > 0) listeningCount += 1;
  }

  const skillPlaced = isPlacedBySkillChecks(progress);
  const placed = skillPlaced !== null ? skillPlaced : isPlacedByLevelResult(progress);

  const mouth = new Set<string>();
  for (const word of progress.due('mouth')) {
    if (speaking.has(word)) mouth.add(word);
  }
  const ear = new Set<string>(progress.due('ear'));

  const open =
    speaking.size >= CALL_PLAN_MINIMUM ||
    placed ||
    progress.setting(SPEAKING_UNLOCKED_KEY) === true;

  const review = [...new Set([...mouth, ...ear])];

  const plan = Object.freeze({
    speaking,
    listeningCount,
    mouth,
    ear,
    open,
    review,
  });

  if (options.remember === true) {
    rememberSpeakingUnlocked(progress, plan);
  }

  return plan;
}

interface PendingCallLaunch {
  readonly route: CallRoute;
  readonly at: number;
  readonly owner: ProgressStore;
}

const LAUNCH_EXPIRY_MS = 5000;
const pendingLaunches = new WeakMap<CallSession, PendingCallLaunch>();

/** Records a user-initiated call tap and navigates to `route` (`CallLaunch.request`). */
export function requestCallLaunch(
  session: CallSession,
  navigator: AppNavigator,
  clock: Clock,
  progress: ProgressStore,
  route: CallRoute,
): void {
  pendingLaunches.set(session, {
    route,
    at: clock.nowMs(),
    owner: progress,
  });
  navigator.go(route);
}

/** Consumes a matching user-initiated call tap within 5 seconds (`CallLaunch.take`). */
export function takeCallLaunch(
  session: CallSession,
  clock: Clock,
  progress: ProgressStore,
  route: CallRoute,
): boolean {
  const tap = pendingLaunches.get(session);
  pendingLaunches.delete(session);
  if (tap === undefined) return false;
  if (tap.owner !== progress) return false;
  if (tap.route.placeId !== route.placeId || tap.route.callId !== route.callId) return false;
  const age = clock.nowMs() - tap.at;
  return age >= 0 && age < LAUNCH_EXPIRY_MS;
}
