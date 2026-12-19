import {
  isMet,
  markMet,
  needsSessionRecheck,
  recordLearningOutcome,
  supportsLearningOutcomes,
  supportsTownProgress,
  townItemProgressKey,
  type ProgressStore,
  type TownEngine,
  type TownPack,
} from '@coqui/contracts';
import type { CompiledQuest, QuestSnapshot } from '@coqui/world';

/** The teaching ledger the house keeps in its save flag: when each word was last taught. */
export type TaughtLedger = Record<string, unknown>;

function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

/** A word taught and missed again within two quests and ten minutes is not asked a second time. */
const TEACHING_WINDOW_MS = 10 * 60 * 1000;

/** True when any quest moved to another step or status between the two snapshots. */
export function questProgressed(before: QuestSnapshot, after: QuestSnapshot): boolean {
  return after.context.quests.some((progress, index) => {
    const was = before.context.quests[index];
    return was === undefined || was.stepIndex !== progress.stepIndex || was.status !== progress.status;
  });
}

/** True when a step was closed by the "I can't speak now" path, not by an answer. */
export function newlyAssisted(before: QuestSnapshot, after: QuestSnapshot): boolean {
  return after.context.quests.some(
    (progress, index) => progress.assisted === true && before.context.quests[index]?.assisted !== true,
  );
}

/**
 * Whether a spoken answer was taken by the step that asked for it, and which option it chose. A
 * taken answer leaves the story where the step's own "recognized" event would (the step may still
 * be playing its reply, so it has not always moved on yet). A miss or a redirect does not.
 */
export function speechTaken(
  before: QuestSnapshot,
  after: QuestSnapshot,
  runtime: CompiledQuest,
): { readonly optionId: string | null } | null {
  if (newlyAssisted(before, after)) return null;
  const objective = runtime.objectives(before).find((entry) => entry.kind === 'step');
  if (objective === undefined) return null;
  const { trigger } = objective;
  const slotId =
    trigger.kind === 'speech'
      ? trigger.turnSlotId
      : trigger.kind === 'choice' && trigger.speech !== null
        ? trigger.speech.turnSlotId
        : null;
  if (slotId === null) return null;
  const options = trigger.kind === 'choice' ? trigger.options.map(({ optionId }) => optionId) : [null];
  const wanted = JSON.stringify(after.context);
  const matches = options.filter(
    (optionId) =>
      JSON.stringify(
        runtime.step(before, {
          type: 'speechRecognized',
          turnSlotId: slotId,
          ...(optionId === null ? {} : { optionId }),
        }).context,
      ) === wanted,
  );
  if (matches.length === 1) return { optionId: matches[0] ?? null };
  if (matches.length > 1 || !questProgressed(before, after)) return matches.length > 1 ? { optionId: null } : null;
  return { optionId: after.context.dialogue?.optionId ?? null };
}

export interface HouseOutcomeInput {
  readonly pack: TownPack;
  readonly progress: ProgressStore;
  readonly nowMs: number;
  /** The quest number the learner was in when the input came. */
  readonly quest: number;
  readonly before: QuestSnapshot;
  readonly after: QuestSnapshot;
  readonly ledger: TaughtLedger;
  /** The engine, which takes words met and checks itself when it offers the calls (see below). */
  readonly engine: TownEngine;
  /** The step the learner was on, to make each check's outcome id its own. */
  readonly step: string;
}

/** An engine that records a met word itself (marks it met, syncs the stage, counts the streak day). */
function metRecorder(engine: TownEngine): ((wordId: string) => void) | null {
  const candidate: unknown = Reflect.get(engine, 'recordWordMet');
  return typeof candidate === 'function' ? (wordId) => void Reflect.apply(candidate, engine, [wordId]) : null;
}

/**
 * What the learner just did, written to their progress the way the house always did it: a check
 * (did they remember a word), a word met (taught), Returns the teaching ledger to
 * keep.
 */
export function recordHouseOutcomes(input: HouseOutcomeInput): TaughtLedger {
  const { pack, progress, quest, before, after, nowMs: now } = input;
  const ledger: TaughtLedger = { ...input.ledger };

  const newChecks = after.context.checks.slice(before.context.checks.length);
  for (const [index, check] of newChecks.entries()) {
    const item = pack.items[check.itemId];
    if (item === undefined) continue;
    const key = townItemProgressKey(item);
    const ear = progress.word(key)?.ear;
    const entry = ledger[key];
    const entryTime = isRecord(entry) ? entry['atMs'] ?? entry['at'] : undefined;
    const withinTeachingInterval =
      isRecord(entry) &&
      typeof entry['quest'] === 'number' &&
      quest - entry['quest'] < 2 &&
      typeof entryTime === 'number' &&
      now - entryTime < TEACHING_WINDOW_MS;
    const notDueYet = (ear?.n ?? 0) > 0 && (ear?.due ?? 0) > now;
    if (
      !withinTeachingInterval &&
      !notDueYet &&
      (needsSessionRecheck(progress, key) || progress.due('ear', now).includes(key))
    ) {
      // Through the engine when it offers it, so the day's learning and streak count it as they do
      // when the engine plays the house; the learner's progress is written directly otherwise.
      if (supportsLearningOutcomes(input.engine)) {
        recordLearningOutcome(input.engine, {
          outcomeId: `family_house:${String(quest)}:${input.step}:${check.itemId}:${String(before.context.checks.length + index)}:${String(now)}`,
          occurredAtMs: now,
          wordId: check.itemId,
          skill: 'ear',
          ok: check.passed,
        });
      } else {
        progress.answer(key, 'ear', { ok: check.passed });
      }
      if (!check.passed) ledger[key] = { quest, atMs: now };
    }
  }

  const known = new Set(before.context.taughtVocabIds);
  for (const itemId of after.context.taughtVocabIds) {
    if (known.has(itemId)) continue;
    const item = pack.items[itemId];
    if (item === undefined) continue;
    const key = townItemProgressKey(item);
    if (isMet(progress, key)) continue;
    const record = metRecorder(input.engine);
    if (!supportsTownProgress(progress)) {
      if ((progress.word(key)?.ear.n ?? 0) > 0) continue;
      progress.answer(key, 'ear', { ok: true, intro: true });
    } else if (record !== null) {
      record(itemId);
    } else {
      markMet(progress, key);
    }
    ledger[key] = { quest, atMs: now };
  }

  return ledger;
}
