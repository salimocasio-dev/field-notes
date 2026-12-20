import {
  addedWordKey, findAddedWord, isMet, markMet, needsSessionRecheck, supportsTownProgress, townItemProgressKey,
  type LearningOutcome, type Skill, type TownItem,
} from '@coqui/contracts';
import { isRecord, ownValue } from './data';
import { TownCalendar } from './daily';
import { canonicalProgressKey, type ActiveChallenge, type WorldState } from './world-state';

interface Target {
  readonly key: string;
  readonly item?: TownItem | undefined;
  readonly saved: boolean;
}

// town_learning_outcome_handler.dart
export class LearningOutcomes {
  readonly #consumed = new WeakSet<ActiveChallenge>();

  constructor(private readonly world: WorldState) {}

  isActiveChallengeConsumed(): boolean {
    const challenge = this.world.activeChallenge;
    return challenge !== null && this.#consumed.has(challenge);
  }

  restoreActiveChallengeConsumed(consumed: boolean): void {
    const challenge = this.world.activeChallenge;
    if (consumed && challenge !== null) this.#consumed.add(challenge);
  }

  recordWordMet(id: string): void {
    this.markTargetMet(this.resolve(id));
    this.world.syncA1StageProgress();
    this.world.recordStreakDayIfMet();
  }

  recordChallenge(challenge: ActiveChallenge, skill: Skill, ok: boolean): void {
    if (this.#consumed.has(challenge) || (challenge.isIntroOnly && !ok)) return;
    this.#consumed.add(challenge);
    const target = this.resolve(challenge.targetWordId);
    if (challenge.isIntroOnly) {
      if (supportsTownProgress(this.world.progress)) this.markTargetMet(target);
      else this.world.progress.answer(target.key, skill, { ok, intro: true });
      this.world.syncA1StageProgress();
    } else {
      this.grade(target, skill, ok, true);
    }
    this.world.recordStreakDayIfMet();
  }

  recordPlan(id: string, remembered: boolean): boolean {
    const { progress, clock, pack, calendar, gradedPlanWordsToday } = this.world;
    const now = clock.nowMs();
    const key = canonicalProgressKey(progress, pack, id);
    const last = progress.word(key)?.ear.ultima ?? 0;
    if (gradedPlanWordsToday.has(key) || (last > 0 && calendar.dayKey(last) === calendar.dayKey(now)) ||
        !progress.due('ear', now).includes(key)) return false;
    const target = this.resolve(id);
    gradedPlanWordsToday.add(target.key);
    this.grade(target, 'ear', remembered, remembered && target.saved);
    return true;
  }

  recordExternal(outcome: LearningOutcome): boolean {
    const { outcomeId, occurredAtMs, wordId, skill, ok } = outcome;
    const { progress, clock, calendar, lastRealDayUtc, externalLearningOutcomeIdsToday, quietMode } = this.world;
    if (outcomeId.trim() === '' || !Number.isFinite(occurredAtMs) || occurredAtMs > clock.nowMs() ||
        externalLearningOutcomeIdsToday.has(outcomeId) ||
        occurredAtMs <= calendar.dayEndMs(TownCalendar.addDays(lastRealDayUtc, -1))) {
      return false;
    }
    const target = this.resolve(wordId);
    if (target.item === undefined && !target.saved) return false;
    if (skill === 'mouth' && (quietMode || (target.saved && !progress.openForSpeaking(target.key)))) return false;
    externalLearningOutcomeIdsToday.add(outcomeId);
    this.grade(target.item === undefined ? target : { ...target, key: townItemProgressKey(target.item) }, skill, ok, true);
    this.world.recordStreakDayIfMet();
    return true;
  }

  recordFamilyHouseMet(id: string): string | null {
    const item = ownValue(this.world.pack.items, id);
    if (item === undefined) return null;
    const key = townItemProgressKey(item);
    const { progress } = this.world;
    if (isMet(progress, key)) return null;
    if (!supportsTownProgress(progress)) {
      const ear = progress.word(key)?.ear;
      if ((ear?.n ?? 0) > 0) return null;
      progress.answer(key, 'ear', { ok: true, intro: true });
    } else {
      this.recordWordMet(id);
    }
    return key;
  }

  recordFamilyHouseCheck(id: string, passed: boolean, quest: number, taughtLedger: Record<string, unknown>): void {
    const item = ownValue(this.world.pack.items, id);
    if (item === undefined) return;
    const key = townItemProgressKey(item);
    const { progress, clock } = this.world;
    const now = clock.nowMs();
    const ear = progress.word(key)?.ear;
    const entry = taughtLedger[key];
    // room_script_host.dart: two quests or ten minutes after the teaching encounter.
    if (isRecord(entry) && typeof entry['quest'] === 'number' && quest - entry['quest'] < 2 &&
        typeof (entry['atMs'] ?? entry['at']) === 'number' &&
        now - Number(entry['atMs'] ?? entry['at']) < 10 * 60 * 1000) return;
    if ((ear?.n ?? 0) > 0 && (ear?.due ?? 0) > now) return;
    if (needsSessionRecheck(progress, key) || progress.due('ear', now).includes(key)) {
      this.grade({ key, item, saved: false }, 'ear', passed, false);
      if (!passed) taughtLedger[key] = { quest, atMs: now };
      this.world.recordStreakDayIfMet();
    }
  }

  canSpeakFamilyHouseItem(id: string): boolean {
    const item = ownValue(this.world.pack.items, id);
    return item !== undefined && this.world.progress.openForSpeaking(townItemProgressKey(item));
  }

  recordFamilyHouseSpeech(id: string): void {
    const item = ownValue(this.world.pack.items, id);
    if (item === undefined || this.world.quietMode || !this.canSpeakFamilyHouseItem(id)) return;
    this.grade({ key: townItemProgressKey(item), item, saved: false }, 'mouth', true, true);
    this.world.recordStreakDayIfMet();
  }

  familyHouseMouthAttempts(id: string): number {
    const item = ownValue(this.world.pack.items, id);
    return item === undefined ? 0 : this.world.progress.word(townItemProgressKey(item))?.mouth.n ?? 0;
  }

  private resolve(id: string): Target {
    const item = this.world.pack.items[id];
    if (item !== undefined) return { key: townItemProgressKey(item), item, saved: false };
    const saved = findAddedWord(this.world.progress, id);
    return saved === null ? { key: id, item: this.world.itemByWordOrLemma(id), saved: false }
      : { key: addedWordKey(saved.word), saved: true };
  }

  private markTargetMet(target: Target): void {
    if (!target.saved) this.world.ensureWordMet(target.key);
    else if (!isMet(this.world.progress, target.key)) markMet(this.world.progress, target.key);
  }

  private grade(target: Target, skill: Skill, ok: boolean, mark: boolean): void {
    const { item, key, saved } = target;
    const { progress, clock } = this.world;
    const area = item?.area;
    const now = clock.nowMs();
    const selectedDue = (): boolean => progress.due(skill, now).includes(key);
    const hadActiveNeed = ok && item?.isCore === true && area != null &&
      (skill !== 'mouth' || this.world.isItemEligibleForSpeaking(item.id)) &&
      selectedDue() && this.world.inspectNeeds(now).dueCoreCounts[area] > 0;
    if (mark) this.markTargetMet(target);
    progress.answer(key, skill, { ok });
    this.world.syncA1StageProgress();
    if (ok && saved) this.world.savedWordCompletedToday = true;
    if (hadActiveNeed && !selectedDue()) {
      this.world.needsClearedToday += 1;
      this.world.slumpLevel = Math.max(0, this.world.slumpLevel - 1);
    }
  }
}
