import {
  jsonInt,
  jsonIntOrNull,
  jsonMap,
  jsonNum,
  optionalString,
  requireArray,
  requireRecord,
  requireString,
} from './json';

// progress.dart: Skill
/** Listening (ear), speaking (mouth) and reading (read). */
export const SKILLS = ['ear', 'mouth', 'read'] as const;
export type Skill = (typeof SKILLS)[number];

// progress.dart: SkillRecord (historia/palabras.js, skill())
/** One skill of one word. `gap` (days) and `due` (epoch ms) may hold fractions. */
export interface SkillRecord {
  readonly etapa: number;
  readonly paso: number;
  readonly seguidas: number;
  readonly fallos: number;
  readonly gap: number;
  readonly due: number;
  readonly aciertos: readonly number[];
  readonly ultima: number;
  readonly aparcada: number;
  readonly marca: number;
  readonly n: number;
  readonly bien: number;
  readonly presunta: number | null;
}

export function makeSkillRecord(fields: Partial<SkillRecord> = {}): SkillRecord {
  return {
    etapa: 0,
    paso: 1,
    seguidas: 0,
    fallos: 0,
    gap: 0,
    due: 0,
    aciertos: [],
    ultima: 0,
    aparcada: 0,
    marca: 0,
    n: 0,
    bien: 0,
    presunta: null,
    ...fields,
  };
}

// progress.dart: SkillRecord.fromJson
export function parseSkillRecord(json: unknown): SkillRecord {
  const record = requireRecord(json, 'SkillRecord');
  const aciertos = record['aciertos'] ?? [];
  return {
    etapa: jsonInt(record['etapa']),
    paso: jsonInt(record['paso'], 1),
    seguidas: jsonInt(record['seguidas']),
    fallos: jsonInt(record['fallos']),
    gap: jsonNum(record['gap']),
    due: jsonNum(record['due']),
    aciertos: requireArray(aciertos, 'SkillRecord.aciertos').map((time) => jsonInt(time)),
    ultima: jsonInt(record['ultima']),
    aparcada: jsonInt(record['aparcada']),
    marca: jsonInt(record['marca']),
    n: jsonInt(record['n']),
    bien: jsonInt(record['bien']),
    presunta: jsonIntOrNull(record['presunta']),
  };
}

// progress.dart: SkillRecord.isUntouched
export function isUntouchedSkill(record: SkillRecord): boolean {
  return (
    record.etapa === 0 &&
    record.paso === 1 &&
    record.seguidas === 0 &&
    record.fallos === 0 &&
    record.gap === 0 &&
    record.due === 0 &&
    record.aciertos.length === 0 &&
    record.ultima === 0 &&
    record.aparcada === 0 &&
    record.marca === 0 &&
    record.n === 0 &&
    record.bien === 0 &&
    record.presunta === null
  );
}

// progress.dart: SkillRecord.toJson
/** Keys in skill()'s order; `presunta` only when set. */
export function skillRecordToJson(record: SkillRecord): Record<string, unknown> {
  return {
    etapa: record.etapa,
    paso: record.paso,
    seguidas: record.seguidas,
    fallos: record.fallos,
    gap: record.gap,
    due: record.due,
    aciertos: [...record.aciertos],
    ultima: record.ultima,
    aparcada: record.aparcada,
    marca: record.marca,
    n: record.n,
    bien: record.bien,
    ...(record.presunta === null ? {} : { presunta: record.presunta }),
  };
}

// progress.dart: WordRecord (palabras.js, rec())
export interface WordRecord {
  readonly w: string;
  readonly primera: number;
  readonly oida: number;
  readonly ear: SkillRecord;
  readonly mouth: SkillRecord;
  readonly read: SkillRecord | null;
}

// progress.dart: WordRecord.fromJson
export function parseWordRecord(json: unknown): WordRecord {
  const record = requireRecord(json, 'WordRecord');
  const read = record['read'];
  return {
    w: requireString(record['w'], 'WordRecord.w'),
    primera: jsonInt(record['primera']),
    oida: jsonInt(record['oida']),
    ear: parseSkillRecord(jsonMap(record['ear'])),
    mouth: parseSkillRecord(jsonMap(record['mouth'])),
    read: read === null || read === undefined ? null : parseSkillRecord(jsonMap(read)),
  };
}

// progress.dart: WordRecord.of
/**
 * The record of one skill. Dart attaches a new `read` record to the word on first use;
 * this value is immutable, so a missing `read` record is returned but not attached.
 */
export function skillOf(word: WordRecord, skill: Skill): SkillRecord {
  if (skill === 'ear') return word.ear;
  if (skill === 'mouth') return word.mouth;
  return word.read ?? makeSkillRecord();
}

// progress.dart: WordRecord.toJson
/** An untouched `read` record is left out, so A1 saves stay byte-identical. */
export function wordRecordToJson(word: WordRecord): Record<string, unknown> {
  return {
    w: word.w,
    primera: word.primera,
    oida: word.oida,
    ear: skillRecordToJson(word.ear),
    mouth: skillRecordToJson(word.mouth),
    ...(word.read === null || isUntouchedSkill(word.read)
      ? {}
      : { read: skillRecordToJson(word.read) }),
  };
}

// progress.dart: StoryRecord (palabras.js, db.cuentos[id])
export interface StoryRecord {
  readonly n: number;
  readonly primera: number;
  readonly ultima: number | null;
  readonly perdido: number | null;
  readonly presunto: number | null;
}

// progress.dart: StoryRecord.fromJson
export function parseStoryRecord(json: unknown): StoryRecord {
  const record = requireRecord(json, 'StoryRecord');
  return {
    n: jsonInt(record['n']),
    primera: jsonInt(record['primera']),
    ultima: jsonIntOrNull(record['ultima']),
    perdido: jsonIntOrNull(record['perdido']),
    presunto: jsonIntOrNull(record['presunto']),
  };
}

// progress.dart: StoryRecord.toJson
export function storyRecordToJson(story: StoryRecord): Record<string, unknown> {
  return {
    n: story.n,
    primera: story.primera,
    ...(story.ultima === null ? {} : { ultima: story.ultima }),
    ...(story.perdido === null ? {} : { perdido: story.perdido }),
    ...(story.presunto === null ? {} : { presunto: story.presunto }),
  };
}

// progress.dart: Decision (juego.js LOG entries)
export interface Decision {
  readonly word: string | null;
  readonly asked: string | null;
  readonly got: string | null;
  readonly ok: boolean;
  readonly ms: number | null;
}

// progress.dart: Decision.fromJson
export function parseDecision(json: unknown): Decision {
  const record = requireRecord(json, 'Decision');
  return {
    word: optionalString(record['word'], 'Decision.word'),
    asked: optionalString(record['asked'], 'Decision.asked'),
    got: optionalString(record['got'], 'Decision.got'),
    ok: record['ok'] === true,
    ms: jsonIntOrNull(record['ms']),
  };
}

// progress.dart: Decision.toJson
export function decisionToJson(decision: Decision): Record<string, unknown> {
  return {
    word: decision.word,
    asked: decision.asked,
    got: decision.got,
    ok: decision.ok,
    ...(decision.ms === null ? {} : { ms: decision.ms }),
  };
}

// progress.dart: StoryResult
/** What a played story hands to the progress store. */
export interface StoryResult {
  readonly id: string;
  readonly focusWords: readonly string[];
  readonly backAgain: readonly string[];
  readonly lost: number;
  readonly log: readonly Decision[];
}

export function makeStoryResult(
  fields: Partial<StoryResult> & Pick<StoryResult, 'id'>,
): StoryResult {
  return { focusWords: [], backAgain: [], lost: 0, log: [], ...fields };
}
