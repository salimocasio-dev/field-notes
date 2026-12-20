// House motion JSON -> THREE.AnimationClip plus contact beats, for the stage's `actionClipResolver`
// (D5). Motion is preloaded from the loopback `/qa-house/motion/` route before mount; the resolver
// itself never touches the network.
import * as THREE from 'three';
import type { TownActionClipResolver } from '@coqui/town-stage';
import type { HouseProfile } from './proof-assets.ts';

interface MotionTrack { readonly name: string; readonly type: string; readonly times: readonly number[]; readonly values: readonly number[] }
interface MotionActor { readonly role: string; readonly prefix: string; readonly tracks: readonly MotionTrack[]; readonly morphs: readonly MotionTrack[] }
export interface MotionJson {
  readonly id: string;
  readonly duration: number;
  readonly contacts: readonly { readonly event: string; readonly seconds: number }[];
  readonly actors: readonly MotionActor[];
}

export async function preloadMotion(profile: HouseProfile): Promise<ReadonlyMap<string, MotionJson>> {
  const wanted = [...new Set(Object.values(profile.cues).flat())];
  const loaded = await Promise.all(wanted.map(async (id) => {
    const response = await fetch(`/qa-house/motion/${id}.json`);
    if (!response.ok) throw new Error(`House motion ${id} is missing (HTTP ${String(response.status)})`);
    return [id, await response.json() as MotionJson] as const;
  }));
  return new Map(loaded);
}

function track(source: MotionTrack, prefix: string): THREE.KeyframeTrack {
  const name = `${prefix}${source.name}`;
  if (source.type === 'quaternion') return new THREE.QuaternionKeyframeTrack(name, [...source.times], [...source.values]);
  if (source.type === 'number') return new THREE.NumberKeyframeTrack(name, [...source.times], [...source.values]);
  return new THREE.VectorKeyframeTrack(name, [...source.times], [...source.values]);
}

/** Which motion family a stage action plays. Actions not listed here accept any cue of the step. */
const ACTION_MOTION: Readonly<Record<string, RegExp>> = {
  pickUp: /pick_up/, place: /put_down/, handOff: /offer|el_vaso|para_papi|un_guineo/, drink: /drink/,
  eat: /eat/, water: /water_plants/, playBall: /bola/, sit: /sit|silla|sofa/, washHands: /wash/, bedtime: /bed|sleep/,
};

export interface MotionChoice {
  readonly action: string;
  readonly actorId: string;
  readonly step: string;
  readonly motion: string | null;
  readonly role: string | null;
  readonly tracks: number;
  readonly beats: readonly number[];
}

/** The motion actor role of a stage actor id. The learner is the kid; the others are named by role. */
export function roleOf(actorId: string, profile: HouseProfile): string | null {
  if (actorId === 'player') return 'kid';
  return profile.actors.some((actor) => actor.role === actorId) ? actorId : null;
}

export function createClipResolver(
  profile: HouseProfile, motions: ReadonlyMap<string, MotionJson>, currentSteps: () => readonly string[],
  log: MotionChoice[],
): TownActionClipResolver {
  return (action, actorId) => {
    const steps = currentSteps();
    const role = roleOf(actorId, profile);
    const step = steps[0] ?? '';
    // The current step first, then the steps just before it: an action starts after the engine has
    // already moved on from the step whose input caused it.
    const candidates = steps.flatMap((name) => (profile.cues[name] ?? []).map((id) => id));
    // A motion is used only when it belongs to the action being played: a pick-up that starts just
    // before a drink step must not play the drink motion.
    const family = ACTION_MOTION[action];
    const ordered = family ? candidates.filter((id) => family.test(id)) : candidates;
    for (const id of ordered) {
      const motion = motions.get(id);
      const actor = motion?.actors.find((entry) => entry.role === role);
      if (!motion || !actor) continue;
      const clip = new THREE.AnimationClip(motion.id, motion.duration,
        [...actor.tracks, ...actor.morphs].map((source) => track(source, actor.prefix)));
      const beats = motion.contacts.map(({ seconds }) => seconds).sort((a, b) => a - b);
      log.push({ action, actorId, step, motion: id, role, tracks: clip.tracks.length, beats });
      return { clip, contactBeatsSec: beats };
    }
    log.push({ action, actorId, step, motion: null, role, tracks: 0, beats: [] });
    return null;
  };
}
