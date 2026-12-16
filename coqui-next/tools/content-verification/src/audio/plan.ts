import { displayValue, isObject } from '../json.ts';
import type { JsonObject } from '../json.ts';
import { castStyle, loadCast, requiredModel, voiceOverrides } from './cast.ts';
import type { CastSpeed } from './cast.ts';
import { PlanError, planJson, planList, planObject } from './json.ts';

export const day1 = {
  id: 'day1',
  rooms: ['family_house_front', 'family_house_living'],
  buildingId: 'family_house',
  timeBlock: 'morning',
  speakerId: 'mama',
  level: 'a1',
  events: ['greet', 'intro', 'poke', 'prompt', 'unrecognized', 'speech_accepted', 'speech_missed', 'wrong_item'],
} as const;

type ClipSource = 'wordTap' | 'line';

export interface ClipSpec {
  readonly id: string;
  readonly source: ClipSource;
  readonly path: string;
  readonly voiceId: string;
  readonly voice: string | null;
  readonly castSpeed: CastSpeed | undefined;
  readonly text: string;
  readonly style: string;
  readonly seconds: number;
  readonly inputTokens: number;
}

export interface Plan {
  readonly model: string;
  readonly dialect: string;
  readonly retakeBuffer: number;
  readonly speakerName: string;
  readonly clips: readonly ClipSpec[];
  readonly silentRuleIds: readonly string[];
  readonly manifestWave1: JsonObject;
  readonly hasCastRegistry: boolean;
}

export function pathIsSafe(path: string): boolean {
  return path !== '' && !/^[/\\]|^[A-Za-z]:/.test(path) && !path.split(/[/\\]/).includes('..');
}

function fromFile(packDir: string, file: string, label: string): JsonObject {
  return planObject(planJson(`${packDir}/${file}`), label);
}

function matchingRules(packDir: string): JsonObject[] {
  const rooms: readonly unknown[] = day1.rooms;
  const events: readonly unknown[] = day1.events;
  const rules = fromFile(packDir, 'dialogue_rules.json', 'rules');
  return planList(rules['rules'], 'rules').map((value) => planObject(value, 'a rule')).filter((rule) => {
    const c = planObject(rule['criteria'], `criteria of ${displayValue(rule['id'])}`);
    return c['speaker'] === day1.speakerId && c['level'] === day1.level && events.includes(c['event']) &&
      (!Object.hasOwn(c, 'building') || c['building'] === day1.buildingId) &&
      (!Object.hasOwn(c, 'timeBlock') || c['timeBlock'] === day1.timeBlock) &&
      (!Object.hasOwn(c, 'room') || rooms.includes(c['room']));
  });
}

function assignVoice(assigned: Map<string, string>, voice: string, speaker: string): void {
  const previous = assigned.get(voice);
  if (previous !== undefined && previous !== speaker) {
    throw new PlanError(`duplicate Gemini voice for ${previous} and ${speaker}`);
  }
  assigned.set(voice, speaker);
}

export function buildPlan(packDir: string, voicesPath?: string): Plan {
  const manifest = fromFile(packDir, 'audio_manifest.json', 'manifest');
  const model = manifest['model'];
  if (model !== requiredModel) {
    throw new PlanError(`audio_manifest.json model is "${displayValue(model)}", it must be ${requiredModel}`);
  }
  const dialect = manifest['dialect'];
  if (typeof dialect !== 'string' || !/^[A-Za-z0-9_-]+$/.test(dialect)) {
    throw new PlanError('audio_manifest.json has no usable "dialect"');
  }
  const estimate = planObject(manifest['costEstimate'], 'costEstimate');
  const waves = planObject(estimate['waves'], 'costEstimate.waves');
  const wave1 = planObject(waves['wave1_a1'], 'costEstimate.waves.wave1_a1');
  const pacingLabel = wave1['pacingStandard'];
  const pacingStyle = wave1['pacingBaselineStyle'];
  if (typeof pacingLabel !== 'string' || typeof pacingStyle !== 'string') {
    throw new PlanError('wave1_a1 has no pacingStandard / pacingBaselineStyle');
  }
  const retakeBuffer = estimate['retakeBufferMultiplier'];
  if (typeof retakeBuffer !== 'number') {
    throw new PlanError('costEstimate.retakeBufferMultiplier is missing');
  }
  const clips = new Map(Object.entries(planObject(manifest['clips'], 'manifest clips')));
  const cast = loadCast(packDir, dialect);
  const overrides = voiceOverrides(voicesPath, cast);
  const assigned = new Map<string, string>();
  if (cast !== null) {
    for (const [id, raw] of clips) {
      const clip = planObject(raw, `clip ${id}`);
      const slot = clip['voiceId'];
      const entry = typeof slot === 'string' ? cast.get(slot) : undefined;
      if (entry === undefined || entry.speaker !== clip['speakerId']) {
        throw new PlanError(`clip ${id} has no matching cast slot: ${displayValue(slot)}`);
      }
      const voice = overrides.get(String(slot)) ?? entry.voice;
      if (voice !== null) assignVoice(assigned, voice.toLowerCase(), entry.speaker);
    }
  }
  const pacing = Object.values(waves).filter(isObject)
    .flatMap((wave) => [wave['pacingStandard'], wave['pacingBaselineStyle']])
    .filter((directive): directive is string => typeof directive === 'string');

  const items = new Map(planList(fromFile(packDir, 'items.json', 'items.json')['items'], 'items').map((raw) => {
    const item = planObject(raw, 'an item');
    return [displayValue(item['id']), item];
  }));
  const picked = new Map<string, ClipSource>();
  function pick(id: string, source: ClipSource): void {
    const clip = clips.get(id);
    if (clip == null) throw new PlanError(`clip "${id}" is selected but missing from audio_manifest.json`);
    const metadata = planObject(planObject(clip, `clip ${id}`)['metadata'], `clip ${id} metadata`);
    if (metadata['wave'] === 1 && !picked.has(id)) picked.set(id, source);
  }

  for (const room of day1.rooms) {
    const data = fromFile(packDir, `rooms/${room}.json`, `room ${room}`);
    for (const touch of planList(data['touchAreas'], `touchAreas of ${room}`)) {
      const item = items.get(displayValue(planObject(touch, 'a touch area')['itemId']));
      const forms = item?.['forms'];
      if (isObject(forms) && typeof forms['clipId'] === 'string') pick(forms['clipId'], 'wordTap');
    }
  }

  const silentRuleIds: string[] = [];
  for (const rule of matchingRules(packDir)) {
    const clipId = rule['clipId'];
    if (typeof clipId === 'string') pick(clipId, 'line');
    else silentRuleIds.push(displayValue(rule['id']));
  }
  let speakerName: string = day1.speakerId;
  for (const raw of planList(fromFile(packDir, 'npcs.json', 'npcs.json')['npcs'], 'npcs')) {
    const npc = planObject(raw, 'an npc');
    if (npc['id'] === day1.speakerId && typeof npc['name'] === 'string') speakerName = npc['name'];
  }

  const specs: ClipSpec[] = [];
  for (const [id, source] of picked) {
    const clip = planObject(clips.get(id), `clip ${id}`);
    const metadata = planObject(clip['metadata'], `metadata of ${id}`);
    const { path, voiceId, text, style } = clip;
    const { dur, tok } = metadata;
    if (typeof path !== 'string' || !pathIsSafe(path)) {
      throw new PlanError(`clip "${id}" has an unsafe path: ${displayValue(path)}`);
    }
    if (typeof voiceId !== 'string' || typeof text !== 'string' || typeof style !== 'string') {
      throw new PlanError(`clip "${id}" lacks voiceId, text or style`);
    }
    if (typeof dur !== 'number' || typeof tok !== 'number') {
      throw new PlanError(`clip "${id}" lacks metadata dur / tok`);
    }
    const castSlot = cast?.get(voiceId);
    const voice = overrides.get(voiceId) ?? castSlot?.voice ?? null;
    if (cast === null && voice !== null) {
      assignVoice(assigned, voice, typeof clip['speakerId'] === 'string' ? clip['speakerId'] : voiceId);
    }
    const legacyStyle = style === pacingLabel || style === `${pacingLabel}.` ? pacingStyle : style;
    specs.push({
      id, source, path, voiceId, text, voice, castSpeed: castSlot?.speed,
      style: castSlot === undefined ? legacyStyle : castStyle(style, pacing, castSlot.speed.guidance),
      seconds: dur, inputTokens: Math.trunc(tok),
    });
  }

  return {
    model, dialect, retakeBuffer, speakerName, clips: specs, silentRuleIds,
    manifestWave1: wave1, hasCastRegistry: cast !== null,
  };
}
