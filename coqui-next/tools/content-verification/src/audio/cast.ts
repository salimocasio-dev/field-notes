import { lstatSync } from 'node:fs';
import { displayValue, trim, wasDouble } from '../json.ts';
import { displayDouble, PlanError, planJson, planList, planObject } from './json.ts';

export const requiredModel = 'gemini-3.8-flash-tts';

interface CastSpeed {
  readonly name: string;
  readonly displayMultiplier: string;
  readonly guidance: string;
}

interface CastSlot {
  readonly speaker: string;
  readonly voice: string | null;
  readonly speed: CastSpeed;
}

export function storedVoice(value: unknown): value is string {
  return typeof value === 'string' && /^voice_[a-z0-9]+$/.exec(value)?.[0] === value;
}

export function prebuiltVoice(value: unknown): value is string {
  return typeof value === 'string' && !value.startsWith('voice_') && /^[A-Za-z][A-Za-z0-9_-]*$/.exec(value)?.[0] === value;
}

export function loadCast(packDir: string, dialect: string): ReadonlyMap<string, CastSlot> | null {
  const path = `${packDir}/cast_voices.json`;
  const stat = lstatSync(path, { throwIfNoEntry: false });
  if (stat === undefined) return null;
  if (!stat.isFile()) throw new PlanError(`expected a regular cast_voices.json file: ${path}`);
  const data = planObject(planJson(path), 'cast_voices.json');
  if (data['schemaVersion'] !== 1 || wasDouble(data, 'schemaVersion') || data['packCode'] !== dialect.split('-')[0] ||
      data['provider'] !== 'google_gemini_tts' || data['model'] !== requiredModel) {
    throw new PlanError('cast_voices.json has an invalid schemaVersion, packCode, provider or model');
  }
  const presets = new Map<string, CastSpeed & { multiplier: number }>();
  for (const [name, raw] of Object.entries(planObject(data['speedPresets'], 'cast speedPresets'))) {
    const preset = planObject(raw, `cast speed preset ${name}`);
    const multiplier = preset['multiplier'];
    const guidance = preset['styleGuidance'];
    if (trim(name) === '' || typeof multiplier !== 'number' || !Number.isFinite(multiplier) || multiplier <= 0 ||
        typeof guidance !== 'string' || trim(guidance) === '') {
      throw new PlanError(`invalid multiplier or styleGuidance for cast preset "${name}"`);
    }
    presets.set(name, {
      name, multiplier, guidance: trim(guidance),
      displayMultiplier: wasDouble(preset, 'multiplier') ? displayDouble(multiplier) : String(multiplier),
    });
  }
  if (presets.size === 0) throw new PlanError('cast speedPresets must contain at least one preset');

  const cast = new Map<string, CastSlot>();
  for (const raw of planList(data['voices'], 'cast voices')) {
    const entry = planObject(raw, 'cast voice');
    const slot = entry['slotId'];
    const speaker = entry['characterId'];
    const slotDialect = entry['dialect'];
    if (typeof speaker !== 'string' || /^[A-Za-z0-9_]+$/.exec(speaker)?.[0] !== speaker ||
        typeof slotDialect !== 'string' || /^[A-Za-z0-9-]+$/.exec(slotDialect)?.[0] !== slotDialect ||
        slot !== `${speaker}__${slotDialect}`) {
      throw new PlanError(`invalid cast slotId "${displayValue(slot)}"`);
    }
    if (cast.has(slot)) throw new PlanError(`duplicate cast slotId "${slot}"`);
    const preset = entry['speed'];
    const speed = typeof preset === 'string' ? presets.get(preset) : undefined;
    if (speed === undefined) throw new PlanError(`unknown cast speed preset for ${slot}`);
    if (entry['speedMultiplier'] !== speed.multiplier) {
      throw new PlanError(`cast speedMultiplier for ${slot} must match preset ${speed.name}`);
    }
    const voice = entry['voiceId'];
    const kind = entry['voiceKind'];
    const status = entry['status'];
    if (status === 'active') {
      if (!(kind === 'stored_custom' && storedVoice(voice) || kind === 'prebuilt' && prebuiltVoice(voice))) {
        throw new PlanError(`invalid active cast voiceId or voiceKind for ${slot}`);
      }
      cast.set(slot, { speaker, voice, speed });
    } else {
      if (status !== 'pending' || kind !== 'unassigned' || voice !== null) {
        throw new PlanError(`invalid pending cast voice for ${slot}: expected an unassigned null voiceId`);
      }
      cast.set(slot, { speaker, voice, speed });
    }
  }
  return cast;
}

export function voiceOverrides(
  path: string | undefined,
  cast: ReadonlyMap<string, CastSlot> | null,
): ReadonlyMap<string, string> {
  if (path === undefined) return new Map();
  const overrides = planObject(planJson(path), 'voices file');
  return new Map(Object.entries(overrides).map(([slot, voice]) => {
    if (cast !== null && !cast.has(slot)) throw new PlanError(`unknown voice slot override "${slot}"`);
    if (!storedVoice(voice) && !(cast !== null && prebuiltVoice(voice))) {
      throw new PlanError(`invalid Gemini voice override for ${slot}`);
    }
    return [slot, voice];
  }));
}

export function castStyle(style: string, pacing: readonly string[], guidance: string): string {
  for (const directive of [...pacing, guidance]) {
    const phrase = trim(directive).replace(/\.+$/, '');
    if (phrase !== '') style = style.replaceAll(`${phrase}.`, '').replaceAll(phrase, '');
  }
  const cues = trim(style.replaceAll('unhurried doting grandmother cadence', 'doting grandmother cadence'))
    .replace(/^[.,;:\s]+/, '');
  if (cues === '') return guidance;
  return `${guidance}${/[.!?]$/.test(guidance) ? ' ' : '. '}${cues}`;
}

export type { CastSpeed };
