// House motion JSON -> THREE.AnimationClip plus contact beats, for the stage's `actionClipResolver`
// (D5). Motion is preloaded from the loopback `/qa-house/motion/` route before mount; the resolver
// itself never touches the network.
import * as THREE from 'three';
import { bindActionClipToRig, type TownActionClipResolver } from '@coqui/town-stage';
import type { HouseProfile } from './proof-assets.ts';
import { cuesFor, mapContacts, type UnmappedContact } from './proof-contacts.ts';
import { bodyTracks, morphTracks, type MotionTrack } from './proof-motion-tracks.ts';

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
  /** Body (joint) tracks exported for the clip, and how many the stage's own binder bound on this actor's real rig. */
  readonly bodyTotal: number;
  readonly bodyBound: number;
  /** Morph targets converted to per-target tracks, how many the binder bound, and the sources skipped (with reasons). */
  readonly morphConverted: number;
  readonly morphBound: number;
  readonly morphSkipped: readonly string[];
  readonly rig: boolean;
  /** The contacts the request that caused this resolver call asked for (from the host's request log), and the authored time each got. */
  readonly requested: readonly string[];
  readonly requestFound: boolean;
  readonly contactSeconds: Readonly<Record<string, number>>;
  readonly contactEvents: Readonly<Record<string, string>>;
  /** Requested contacts with no authored landmark in the selected motion (never given another landmark's time). */
  readonly unmapped: readonly UnmappedContact[];
}

/** Diagnostic controls, never a shipping path: `rebase-hips` lowers kid hips to the rest height; `prefix` re-adds the cast prefix (the old, wrong naming). */
export type MotionControl = 'rebase-hips' | 'prefix' | null;

/** The target names of a mesh in the rig, in index order (null when the rig has no such mesh). */
function targetsIn(rig: THREE.Object3D, meshName: string): readonly string[] | null {
  let found: readonly string[] | null = null;
  rig.traverse((node) => {
    if (found !== null || !(node instanceof THREE.Mesh) || node.name.toLowerCase() !== meshName.toLowerCase()) return;
    const dictionary = node.morphTargetDictionary;
    if (!dictionary) return;
    found = Object.entries(dictionary).sort((a, b) => a[1] - b[1]).map(([name]) => name);
  });
  return found;
}

/** The motion actor role of a stage actor id. The learner is the kid; the others are named by role. */
export function roleOf(actorId: string, profile: HouseProfile): string | null {
  if (actorId === 'player') return 'kid';
  return profile.actors.some((actor) => actor.role === actorId) ? actorId : null;
}

export function createClipResolver(
  profile: HouseProfile, motions: ReadonlyMap<string, MotionJson>, currentSteps: () => readonly string[],
  log: MotionChoice[], rigOf: (actorId: string) => THREE.Object3D | null,
  requestOf: (action: string, actorId: string) => { readonly contacts: readonly string[]; readonly target: string | null } | null, control: MotionControl = null,
): TownActionClipResolver {
  return (action, actorId) => {
    // The request is claimed once per call, before any motion is chosen, so a call that plays no motion still uses up its own request.
    const request = requestOf(action, actorId);
    const steps = currentSteps();
    const role = roleOf(actorId, profile);
    const step = steps[0] ?? '';
    // Only the cues of the step whose input caused the action (the host puts that step first, because
    // the engine has already moved on when the action starts). A cue of any other step is never played.
    // A ball is played by its own cue: the small ball never plays the large-ball motion.
    const candidates = cuesFor(action, request?.target ?? null, profile.cues[step] ?? []);
    // A motion is used only when it belongs to the action being played: a pick-up that starts just
    // before a drink step must not play the drink motion.
    const family = ACTION_MOTION[action];
    const ordered = family ? candidates.filter((id) => family.test(id)) : candidates;
    for (const id of ordered) {
      const motion = motions.get(id);
      const actor = motion?.actors.find((entry) => entry.role === role);
      if (!motion || !actor) continue;
      const rebased = (source: MotionTrack): MotionTrack => {
        // Diagnostic control only: a kid clip whose hips run above the kid's own rest hips (43.1 cm here, measured at idle) is lowered so its highest hips sit at 43.1.
        if (control !== 'rebase-hips' || role !== 'kid' || !source.name.endsWith('Hips.position')) return source;
        const ys = source.values.filter((_, index) => index % 3 === 1);
        if (Math.min(...ys) < 50) return source;
        return { ...source, values: source.values.map((value, index) => (index % 3 === 1 ? value - (Math.max(...ys) - 43.1) : value)) };
      };
      const rig = rigOf(actorId);
      const joints = bodyTracks(actor.tracks.map(rebased), control === 'prefix' ? (name) => `${actor.prefix}${name}` : undefined);
      const converted = morphTracks(actor.morphs, (mesh) => (rig ? targetsIn(rig, mesh) : null));
      // The stage's own binder, on the real rig, decides what plays: count what binds.
      const bound = (tracks: THREE.KeyframeTrack[]) => (rig && tracks.length ? bindActionClipToRig(new THREE.AnimationClip(motion.id, motion.duration, tracks), rig)?.preservedTracks.total ?? 0 : 0);
      const clip = new THREE.AnimationClip(motion.id, motion.duration, [...joints, ...converted.tracks]);
      // One time per requested contact, in the request's order, each from the landmark that names it.
      const mapped = mapContacts(action, request?.contacts ?? [], motion.id, role, motion.contacts.map(({ event, seconds }) => ({ event, seconds })));
      const beats = [...mapped.seconds];
      log.push({
        action, actorId, step, motion: id, role, tracks: clip.tracks.length, beats, bodyTotal: joints.length, bodyBound: bound(joints),
        morphConverted: converted.tracks.length, morphBound: bound(converted.tracks), morphSkipped: converted.skipped.map((item) => `${item.source}: ${item.reason}`), rig: rig !== null,
        requested: request?.contacts ?? [], requestFound: request !== null, contactSeconds: mapped.byContact, contactEvents: mapped.events, unmapped: mapped.unmapped,
      });
      return { clip, contactBeatsSec: beats };
    }
    log.push({ action, actorId, step, motion: null, role, tracks: 0, beats: [], bodyTotal: 0, bodyBound: 0, morphConverted: 0, morphBound: 0, morphSkipped: [], rig: rigOf(actorId) !== null,
      requested: request?.contacts ?? [], requestFound: request !== null, contactSeconds: {}, contactEvents: {}, unmapped: [] });
    return null;
  };
}
