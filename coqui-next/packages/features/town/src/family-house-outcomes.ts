import {
  isMet,
  markMet,
  needsSessionRecheck,
  supportsTownProgress,
  townItemProgressKey,
  type HouseTurnSlot,
  type ProgressStore,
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

export interface SpokenTurn {
  readonly slot: HouseTurnSlot | null;
  /** The compiled quest the adapter plays, stepped read-only to tell which answer was accepted. */
  readonly runtime: CompiledQuest;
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

/** The item a recognized answer earns, or null when no answer was accepted. */
export function spokenItemId(before: QuestSnapshot, after: QuestSnapshot, turn: SpokenTurn): string | null {
  const { slot, runtime } = turn;
  if (slot === null) return null;
  const taken = speechTaken(before, after, runtime);
  if (taken === null) return null;
  if (slot.shape === 'plain') return slot.options[0]?.coreItemId ?? null;
  return slot.options.find((option) => option.id === taken.optionId)?.coreItemId ?? null;
}

export interface HouseOutcomeInput {
  readonly pack: TownPack;
  readonly progress: ProgressStore;
  readonly quietMode: boolean;
  readonly nowMs: number;
  /** The quest number the learner was in when the input came. */
  readonly quest: number;
  readonly before: QuestSnapshot;
  readonly after: QuestSnapshot;
  /** Set only when the input was a spoken answer. */
  readonly speech: SpokenTurn | null;
  readonly ledger: TaughtLedger;
}

/**
 * What the learner just did, written to their progress the way the house always did it: a check
 * (did they remember a word), a word met (taught), a word spoken. Returns the teaching ledger to
 * keep.
 */
export function recordHouseOutcomes(input: HouseOutcomeInput): TaughtLedger {
  const { pack, progress, quest, before, after, nowMs: now } = input;
  const ledger: TaughtLedger = { ...input.ledger };

  for (const check of after.context.checks.slice(before.context.checks.length)) {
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
      progress.answer(key, 'ear', { ok: check.passed });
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
    if (!supportsTownProgress(progress)) {
      if ((progress.word(key)?.ear.n ?? 0) > 0) continue;
      progress.answer(key, 'ear', { ok: true, intro: true });
    } else {
      markMet(progress, key);
    }
    ledger[key] = { quest, atMs: now };
  }

  if (input.speech !== null && !input.quietMode) {
    const itemId = spokenItemId(before, after, input.speech);
    const item = itemId === null ? undefined : pack.items[itemId];
    if (item !== undefined) {
      const key = townItemProgressKey(item);
      if (progress.openForSpeaking(key)) {
        if (supportsTownProgress(progress) && !isMet(progress, key)) markMet(progress, key);
        progress.answer(key, 'mouth', { ok: true });
      }
    }
  }
  return ledger;
}
