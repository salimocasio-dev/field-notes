import {
  type AnswerDetails,
  type Clock,
  type PlacementOptions,
  type Rng,
  type Skill,
  isUntouchedSkill,
  parseSkillRecord,
  SKILLS,
} from '@coqui/contracts';
import { PalabrasWordRecords } from './palabras-word-records';
import {
  increment,
  isList,
  isObject,
  jsNumber,
  numberAt,
  numberOrZero,
  own,
  requireList,
  requireString,
  type StoredObject,
} from './stored-json';
import { civilTime, DAY_MS, StudyCalendar } from './study-calendar';

const SLOW_MS = 2000;
const RETRY_DELAY = 10 * 60_000;
const LEGACY_PARK_DURATION = 7 * DAY_MS;
const localCalendar = new StudyCalendar();

// Unlike counters, paso starts at one in parseSkillRecord.
function skillStep(record: StoredObject): number {
  const step = jsNumber(own(record, 'paso') ?? 1);
  return Number.isFinite(step) ? step : 1;
}

function finiteTimestamp(value: unknown): number | null {
  if (typeof value === 'boolean' || !value) return null;
  const time = jsNumber(value);
  return Number.isFinite(time) ? Math.trunc(time) : null;
}

function validateSpreadRange(minDays: number, maxDays: number): void {
  if (!Number.isInteger(minDays) || minDays < 1)
    throw new RangeError('minDays must be an integer >= 1.');
  if (!Number.isInteger(maxDays) || maxDays < minDays)
    throw new RangeError('maxDays must be an integer >= minDays.');
}

function drawSpreadDays(rng: Rng, minDays: number, maxDays: number): number {
  const span = maxDays - minDays + 1;
  return minDays + Math.max(0, Math.min(span - 1, Math.floor(rng.next() * span)));
}

/** Updates word records and computes review dates on the store's study calendar. */
export class PalabrasScheduler {
  static readonly maxStage = 4;

  constructor(
    private readonly records: PalabrasWordRecords,
    private readonly clock: Clock,
    private readonly calendar: StudyCalendar,
    private readonly legacyIntroMiss: boolean,
    private readonly legacyScheduler: boolean,
  ) {}

  /** Restores retry dates overwritten by the legacy seven-day park. */
  static clearLegacyParks(words: unknown): void {
    if (!isObject(words)) return;
    for (const word of Object.values(words)) {
      if (!isObject(word)) continue;
      for (const skill of SKILLS) {
        const record = word[skill];
        if (!isObject(record)) continue;
        const park = record['aparcada'];
        if (typeof park !== 'number' || !Number.isFinite(park) || park <= 0) continue;
        record['aparcada'] = 0;
        const retryDue = park - LEGACY_PARK_DURATION + RETRY_DELAY;
        if (record['due'] === park && retryDue > 0) record['due'] = retryDue;
      }
    }
  }

  private nextMorning(t: number): number {
    if (this.legacyScheduler) return civilTime(localCalendar.dateAt(t), false, 4) + DAY_MS;
    return this.calendar.nextMorning(t);
  }

  // palabras.js: oida. It does not save.
  hear(w: string): StoredObject {
    const record = this.records.ensureWord(w);
    delete record['agregada'];
    delete record['earAgregada'];
    increment(record, 'oida');
    const ear = this.records.skillOf(record, 'ear');
    if (numberAt(ear, 'etapa') < 1) ear['etapa'] = 1;
    if (!ear['due']) {
      ear['due'] = this.nextMorning(this.clock.nowMs());
      ear['gap'] = 1;
    }
    return record;
  }

  isStoryReturn(word: string, at: number): boolean {
    const record = this.records.scheduledWord(word);
    if (!record) return false;
    const ear = this.records.skillOf(record, 'ear');
    return Boolean(ear['due']) && numberAt(ear, 'due') <= at;
  }

  // palabras.js: responde.
  grade(
    w: string,
    skill: Skill,
    { ok, ms, intro = false }: AnswerDetails,
  ): { record: StoredObject; changed: boolean } {
    const word = this.records.ensureWord(w);
    const e =
      skill === 'read' ? this.records.ensureSkill(word, skill) : this.records.skillOf(word, skill);
    const t = this.clock.nowMs();
    const changed = { record: e, changed: true };
    const countAnswer = () => {
      increment(e, 'n');
      if (ok) increment(e, 'bien');
      e['ultima'] = t;
    };
    if (this.legacyScheduler) {
      countAnswer();
      const prevGap = numberOrZero(e['gap']);
      if (intro) this.applyIntro(e, t, ok);
      else if (ok) this.applyNormalSuccess(e, t, ms, prevGap);
      else this.applyMiss(e, t, prevGap);
      return changed;
    }

    const prevN = numberAt(e, 'n');
    const prevUltima = numberAt(e, 'ultima');
    const prevGap = numberOrZero(e['gap']);
    const prevDue = numberOrZero(e['due']);
    const prevFallos = numberAt(e, 'fallos');
    const wasRecheck = skill === 'ear' && Boolean(word['recheck']);
    const today = this.calendar.dayKey(t);
    const alreadyGradedToday =
      prevN > 0 && Number.isFinite(prevUltima) && this.calendar.dayKey(prevUltima) === today;

    if (wasRecheck && ok) {
      delete word['recheck'];
      countAnswer();
      e['fallos'] = 0;
      if (numberAt(e, 'etapa') < 2) e['etapa'] = 2;
      if (!e['gap']) e['gap'] = 1;
      if (!e['due'] || numberAt(e, 'due') <= t) e['due'] = this.nextMorning(t);
      if (!intro) {
        const aciertos = requireList(e['aciertos'], 'aciertos');
        const lastTs = finiteTimestamp(aciertos.at(-1));
        if (lastTs === null || this.calendar.dayKey(lastTs) !== today) aciertos.push(t);
      }
      return changed;
    }

    if (alreadyGradedToday && ok) {
      const isParked = numberAt(e, 'aparcada') > t;
      const dueLaterToday =
        !isParked &&
        Number.isFinite(prevDue) &&
        prevDue > t &&
        // Imported due values may be beyond the supported Date range.
        prevDue < this.calendar.nextMorning(t) &&
        this.calendar.dayKey(prevDue) === today;
      if (prevFallos === 0 && (prevDue === 0 || (prevDue > t && (intro || !dueLaterToday)))) {
        return { record: e, changed: false };
      }
      countAnswer();
      e['fallos'] = 0;
      const keptGap = prevGap > 0 ? prevGap : 1;
      e['gap'] = keptGap;
      e['due'] = intro ? this.nextMorning(t) : t + keptGap * DAY_MS;
      return changed;
    }

    countAnswer();
    if (intro) this.applyIntro(e, t, ok);
    else if (ok) this.applyNormalSuccess(e, t, ms, prevGap, { prevN, prevUltima, prevDue });
    else this.applyMiss(e, t, prevGap);
    return changed;
  }

  private applyIntro(e: StoredObject, t: number, ok: boolean): void {
    if (ok && numberAt(e, 'etapa') < 2) e['etapa'] = 2;
    if (numberAt(e, 'etapa') < 1) e['etapa'] = 1;
    if (!e['due']) {
      e['due'] = this.nextMorning(t);
      e['gap'] = 1;
    }
    // Coquí brings a missed intro word back later in the session. Replay can retain a park.
    if (!ok && !this.legacyIntroMiss && !(numberAt(e, 'aparcada') > t)) e['due'] = t + RETRY_DELAY;
  }

  private applyNormalSuccess(
    e: StoredObject,
    t: number,
    ms: number | null | undefined,
    prevGap: number,
    early?: { prevN: number; prevUltima: number; prevDue: number },
  ): void {
    e['fallos'] = 0;
    increment(e, 'seguidas');
    const paso = skillStep(e);
    if (numberAt(e, 'seguidas') >= 2 && paso < 4) {
      e['paso'] = paso + 1;
      e['seguidas'] = 0;
    }
    const slow = ms != null && ms > SLOW_MS;
    // Right but slow: counts as right, the gap is not stretched.
    if (!slow) {
      let waitStart: number | undefined;
      if (early !== undefined && prevGap > 0 && early.prevDue > 0 && t < early.prevDue) {
        if (early.prevN > 0 && Number.isFinite(early.prevUltima) && early.prevUltima > 0) {
          waitStart = early.prevUltima;
        } else if (early.prevN === 0 && e['presunta']) {
          waitStart = early.prevDue - prevGap * DAY_MS;
        }
      }
      if (waitStart === undefined) {
        e['gap'] = Math.max(1, (prevGap > 0 ? prevGap : 1) * 2.5);
      } else {
        const elapsed = (t - waitStart) / DAY_MS;
        const fraction = Math.max(0, Math.min(1, elapsed / prevGap));
        e['gap'] = Math.max(1, prevGap * (1 + (2.5 - 1) * fraction));
      }
    }
    const aciertos = requireList(e['aciertos'], 'aciertos');
    aciertos.push(t);
    e['due'] = t + numberOrZero(e['gap']) * DAY_MS;
    if (numberAt(e, 'etapa') < 2) e['etapa'] = 2;
    if (numberAt(e, 'etapa') < 3 && aciertos.length > 0) e['etapa'] = 3;
    if (aciertos.length >= 3 && jsNumber(aciertos.at(-1)) - jsNumber(aciertos[0]) >= 14 * DAY_MS) {
      e['etapa'] = 4;
    }
  }

  private applyMiss(e: StoredObject, t: number, prevGap: number): void {
    e['seguidas'] = 0;
    increment(e, 'fallos');
    const paso = skillStep(e);
    if (paso > 1) e['paso'] = paso - 1;
    if (numberAt(e, 'etapa') > 3) e['etapa'] = 3;
    e['gap'] = Math.max(1, (prevGap > 0 ? prevGap : 1) / 3);
    e['due'] = t + RETRY_DELAY;
    if (numberAt(e, 'fallos') >= 3) {
      if (this.legacyScheduler) {
        e['aparcada'] = t + LEGACY_PARK_DURATION;
        e['due'] = e['aparcada'];
      } else {
        e['aparcada'] = 0;
      }
      e['marca'] = 1;
      e['fallos'] = 0;
      e['etapa'] = Math.min(numberOrZero(e['etapa']), 2);
      e['aciertos'] = [];
    }
  }

  // palabras.js: presume.
  presume(words: readonly string[]): number {
    const t = this.clock.nowMs();
    for (const w of words) {
      const r = this.records.ensureWord(w);
      delete r['agregada'];
      delete r['earAgregada'];
      const ear = this.records.skillOf(r, 'ear');
      if (numberAt(ear, 'etapa') < 3) this.placeEar(ear, 1, this.nextMorning(t));
    }
    return t;
  }

  presumeSpread(words: readonly string[], { rng, minDays, maxDays }: PlacementOptions): number {
    validateSpreadRange(minDays, maxDays);
    const t = this.clock.nowMs();
    for (const w of words) {
      const r = this.records.ensureWord(w);
      delete r['agregada'];
      delete r['earAgregada'];
      r['met'] = true;
      delete r['recheck'];
      const ear = this.records.skillOf(r, 'ear');
      if (numberAt(ear, 'etapa') < 3) {
        const days = drawSpreadDays(rng, minDays, maxDays);
        this.placeEar(ear, days, t + days * DAY_MS);
      }
    }
    return t;
  }

  private placeEar(ear: StoredObject, gap: number, due: number): void {
    ear['etapa'] = 3;
    ear['paso'] = Math.max(skillStep(ear), 2);
    ear['gap'] = gap;
    ear['due'] = due;
    ear['presunta'] = 1;
  }

  presumeSkillSpread(skill: Skill, words: readonly string[], options: PlacementOptions): string[] {
    if (skill !== 'read' && skill !== 'mouth') throw new TypeError('skill must be read or mouth.');
    const { rng, minDays, maxDays } = options;
    validateSpreadRange(minDays, maxDays);
    const t = this.clock.nowMs();
    const placed: string[] = [];
    for (const word of words) {
      const existing = this.records.scheduledWord(word);
      const target = isObject(existing) ? existing[skill] : undefined;
      if (isObject(target) && !isUntouchedSkill(parseSkillRecord(target))) continue;

      const record = this.records.ensureWord(word, t);
      const schedule = this.records.ensureSkill(record, skill);
      // Older untouched records can omit fields used by grading.
      for (const [key, value] of Object.entries(PalabrasWordRecords.newSkill()))
        schedule[key] ??= value;
      const days = drawSpreadDays(rng, minDays, maxDays);
      schedule['etapa'] = 3;
      schedule['paso'] = 2;
      schedule['presunta'] = 1;
      schedule['gap'] = days;
      schedule['due'] = t + days * DAY_MS;
      placed.push(word);
    }
    return placed;
  }

  isMet(w: string): boolean {
    const record = this.records.scheduledWord(w);
    return isObject(record) && Boolean(record['met']);
  }

  needsSessionRecheck(w: string): boolean {
    const record = this.records.scheduledWord(w);
    return isObject(record) && Boolean(record['recheck']);
  }

  markMet(w: string): boolean {
    if (this.isMet(w)) return false;
    const record = this.records.ensureWord(w);
    delete record['agregada'];
    record['met'] = true;
    record['recheck'] = true;
    return true;
  }

  isFullyLearned(w: string): boolean {
    const record = this.records.scheduledWord(w);
    const mouth = isObject(record) ? record['mouth'] : undefined;
    return isObject(mouth) && numberAt(mouth, 'bien') > 0;
  }

  // palabras.js: abiertaHabla.
  openForSpeaking(w: string): boolean {
    const record = this.records.scheduledWord(w);
    if (!isObject(record)) return false;
    const ear = record['ear'];
    const mouth = record['mouth'];
    const hasSpoken = isObject(mouth) && numberAt(mouth, 'n') > 0;
    if (this.legacyScheduler) return (isObject(ear) && numberAt(ear, 'etapa') >= 3) || hasSpoken;
    if (hasSpoken) return true;
    if (!isObject(ear)) return false;
    if (ear['presunta'] || numberAt(ear, 'etapa') >= PalabrasScheduler.maxStage) return true;
    const aciertos = ear['aciertos'];
    if (!isList(aciertos) || aciertos.length < 2) return false;
    const days = new Set<string>();
    for (const timestamp of aciertos) {
      const time = finiteTimestamp(timestamp);
      if (time !== null) {
        days.add(this.calendar.dayKey(time));
        if (days.size >= 2) return true;
      }
    }
    return false;
  }

  // palabras.js: vence. Most overdue first. As in palabras.js, an at of 0 means now.
  due(skill: Skill, at?: number | null): readonly string[] {
    const t = at || this.clock.nowMs();
    const due: { word: string; time: number }[] = [];
    for (const record of this.records.inJsOrder) {
      if (skill === 'read' && !isObject(own(record, skill))) continue;
      const e = this.records.skillOf(record, skill);
      const time = numberAt(e, 'due');
      if (
        numberAt(e, 'etapa') > 0 &&
        Boolean(e['due']) &&
        time <= t &&
        !(numberAt(e, 'aparcada') > t)
      ) {
        const word = requireString(isObject(record) ? record['w'] : undefined, 'w');
        due.push({ word, time });
      }
    }
    return due.sort((a, b) => a.time - b.time).map(({ word }) => word);
  }
}
