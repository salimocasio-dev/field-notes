import {
  TOWN_ACTION_CONTRACT_VERSION,
  type TownActionSupport,
} from '@coqui/contracts';
import * as THREE from 'three';

export type HouseActionKind =
  | 'pickup'
  | 'handOff'
  | 'drink'
  | 'eatGuineo'
  | 'water'
  | 'washHands'
  | 'sit'
  | 'stand'
  | 'bedtime'
  | 'cook'
  | 'wipeCounter'
  | 'listenRadio'
  | 'browseShelf'
  | 'tendCart'
  | 'tendPlant'
  | 'converse';

export const TOWN_HOUSE_ACTION_NAMES = [
  'pickup',
  'pickUp',
  'place',
  'handOff',
  'handoff',
  'give',
  'drink',
  'drinkWater',
  'drinkJuice',
  'eat',
  'eatGuineo',
  'eatBanana',
  'water',
  'waterPlant',
  'washHands',
  'sit',
  'sitDown',
  'stand',
  'standUp',
  'bedtime',
  'sleep',
  'goToBed',
  'lieDown',
  'cook',
  'wipeCounter',
  'listenRadio',
  'browseShelf',
  'tendCart',
  'tendPlant',
  'converse',
] as const;

export const TOWN_STAGE_ACTION_SUPPORT: TownActionSupport = Object.freeze({
  version: TOWN_ACTION_CONTRACT_VERSION,
  actions: TOWN_HOUSE_ACTION_NAMES,
  sustained: true,
  handOff: true,
});

const ACTION_KIND_BY_NAME: Readonly<Record<string, HouseActionKind>> = {
  pickup: 'pickup',
  pickUp: 'pickup',
  place: 'pickup',
  handOff: 'handOff',
  handoff: 'handOff',
  give: 'handOff',
  drink: 'drink',
  drinkWater: 'drink',
  drinkJuice: 'drink',
  eat: 'eatGuineo',
  eatGuineo: 'eatGuineo',
  eatBanana: 'eatGuineo',
  water: 'water',
  waterPlant: 'water',
  washHands: 'washHands',
  sit: 'sit',
  sitDown: 'sit',
  stand: 'stand',
  standUp: 'stand',
  bedtime: 'bedtime',
  sleep: 'bedtime',
  goToBed: 'bedtime',
  lieDown: 'bedtime',
  cook: 'cook',
  wipeCounter: 'wipeCounter',
  listenRadio: 'listenRadio',
  browseShelf: 'browseShelf',
  tendCart: 'tendCart',
  tendPlant: 'tendPlant',
  converse: 'converse',
};

export function resolveHouseActionKind(action: string): HouseActionKind | null {
  return ACTION_KIND_BY_NAME[action] ?? null;
}

export interface HouseActionSpec {
  readonly kind: HouseActionKind;
  readonly durationSec: number;
  readonly contactFractions: readonly number[];
  readonly candidateAssetIds?: readonly string[];
}

export const HOUSE_ACTION_SPECS: Readonly<Record<HouseActionKind, HouseActionSpec>> = {
  pickup: {
    kind: 'pickup',
    durationSec: 0.72,
    contactFractions: [0.46, 0.84],
  },
  handOff: {
    kind: 'handOff',
    durationSec: 0.9,
    contactFractions: [0.5, 0.86],
    candidateAssetIds: ['house_para_papi', 'house_el_vaso_de_agua'],
  },
  drink: {
    kind: 'drink',
    durationSec: 1.0,
    contactFractions: [0.54, 0.88],
    candidateAssetIds: ['house_drink_water', 'house_el_vaso_de_agua'],
  },
  eatGuineo: {
    kind: 'eatGuineo',
    durationSec: 0.95,
    contactFractions: [0.52, 0.86],
  },
  water: {
    kind: 'water',
    durationSec: 1.05,
    contactFractions: [0.55, 0.88],
  },
  washHands: {
    kind: 'washHands',
    durationSec: 1.1,
    contactFractions: [0.5, 0.88],
  },
  sit: {
    kind: 'sit',
    durationSec: 0.55,
    contactFractions: [0.85],
  },
  stand: {
    kind: 'stand',
    durationSec: 0.5,
    contactFractions: [0.75],
  },
  bedtime: {
    kind: 'bedtime',
    durationSec: 0.75,
    contactFractions: [0.85],
  },
  // Ambient verbs (Living Town): procedural poses only, so no candidate assets.
  cook: { kind: 'cook', durationSec: 1.5, contactFractions: [0.5] },
  wipeCounter: { kind: 'wipeCounter', durationSec: 1.4, contactFractions: [0.5] },
  listenRadio: { kind: 'listenRadio', durationSec: 1.6, contactFractions: [0.5] },
  browseShelf: { kind: 'browseShelf', durationSec: 1.4, contactFractions: [0.5] },
  tendCart: { kind: 'tendCart', durationSec: 1.4, contactFractions: [0.5] },
  tendPlant: { kind: 'tendPlant', durationSec: 1.2, contactFractions: [0.5] },
  converse: { kind: 'converse', durationSec: 1.6, contactFractions: [0.5] },
};

const ACTION_CANDIDATE_ASSETS: Readonly<Record<string, readonly string[]>> = {
  drinkWater: ['house_drink_water', 'house_el_vaso_de_agua'],
  drinkJuice: ['house_drink_juice'],
  handOff: ['house_para_papi', 'house_el_vaso_de_agua'],
  handoff: ['house_para_papi', 'house_el_vaso_de_agua'],
  give: ['house_para_papi', 'house_el_vaso_de_agua'],
};

export function resolveActionCandidateAssetIds(action: string): readonly string[] {
  const specific = ACTION_CANDIDATE_ASSETS[action];
  if (specific) return specific;
  const kind = resolveHouseActionKind(action);
  if (!kind) return [];
  return HOUSE_ACTION_SPECS[kind].candidateAssetIds ?? [];
}

export interface ActionClipTrackSummary {
  readonly body: number;
  readonly grip: number;
  readonly hair: number;
  readonly facial: number;
  readonly total: number;
}

export interface BoundActionClip {
  readonly clip: THREE.AnimationClip;
  readonly durationSec: number;
  readonly contactBeatsSec: readonly number[];
  readonly preservedTracks: ActionClipTrackSummary;
}

function extractClipBaseName(name: string): string {
  const trimmed = name
    .trim()
    .replace(/^(?:Armature|Root|Rig)[|/:]/i, '')
    .replace(/[|/:](?:baselayer|layer\d+)$/i, '')
    .trim();
  const lastSep = Math.max(trimmed.lastIndexOf('|'), trimmed.lastIndexOf('/'));
  return lastSep >= 0 ? trimmed.slice(lastSep + 1).trim() : trimmed;
}

function tokenizeName(name: string): readonly string[] {
  const base = extractClipBaseName(name)
    .replace(/([a-z0-9])([A-Z])/g, '$1 $2')
    .replace(/([a-z])([0-9])/gi, '$1 $2')
    .toLowerCase();
  return base.split(/[^a-z0-9]+/).filter(Boolean);
}

const ACTION_ALIAS_TOKEN_SETS: Readonly<Record<HouseActionKind, readonly (readonly string[])[]>> = {
  pickup: [['pickup'], ['pick', 'up'], ['grab'], ['take']],
  handOff: [['hand', 'off'], ['handoff'], ['give'], ['pass']],
  drink: [['drink'], ['drink', 'water'], ['drink', 'juice'], ['sip']],
  eatGuineo: [['eat', 'guineo'], ['eat', 'banana'], ['eat']],
  water: [['water', 'plant'], ['water'], ['pour']],
  washHands: [['wash', 'hands'], ['wash', 'hand'], ['wash']],
  sit: [['sit', 'down'], ['sit'], ['seated']],
  stand: [['stand', 'up'], ['stand']],
  bedtime: [['bedtime'], ['sleep'], ['go', 'to', 'bed'], ['lie', 'down'], ['bed']],
  cook: [],
  wipeCounter: [],
  listenRadio: [],
  browseShelf: [],
  tendCart: [],
  tendPlant: [],
  converse: [],
};

const CLIP_NOISE_TOKENS = new Set(['anim', 'animation', 'clip', 'action', 'cycle', 'loop', 'pose']);

function scoreClipTokens(
  clipTokens: readonly string[],
  targetSequences: readonly (readonly string[])[],
  exactTokens: readonly string[],
): number {
  if (clipTokens.length === 0) return 0;
  const meaningful = clipTokens.filter((t) => !CLIP_NOISE_TOKENS.has(t) && !/^\d+$/.test(t));
  const check = meaningful.length > 0 ? meaningful : clipTokens;

  if (
    exactTokens.length > 0 &&
    check.length === exactTokens.length &&
    exactTokens.every((t, i) => check[i] === t)
  ) {
    return 100;
  }

  for (const seq of targetSequences) {
    if (check.length === seq.length && seq.every((t, i) => check[i] === t)) {
      return 80 + seq.length;
    }
  }

  const joined = check.join('');
  if (exactTokens.length > 0 && joined === exactTokens.join('')) {
    return 90;
  }

  let bestPartial = 0;
  for (const seq of targetSequences) {
    if (seq.every((t) => check.includes(t))) {
      bestPartial = Math.max(bestPartial, 40 + seq.length * 5 - Math.abs(check.length - seq.length));
    }
  }
  return bestPartial;
}

export function selectAuthoredActionClip(
  action: string,
  clips: readonly THREE.AnimationClip[],
): THREE.AnimationClip | null {
  if (clips.length === 0) return null;
  const kind = resolveHouseActionKind(action);
  const exactTokens = tokenizeName(action);
  const sequences: (readonly string[])[] = [exactTokens];
  if (kind) {
    sequences.push(tokenizeName(kind));
    for (const alias of ACTION_ALIAS_TOKEN_SETS[kind]) {
      sequences.push(alias);
    }
  }

  let bestClip: THREE.AnimationClip | null = null;
  let bestScore = 0;
  for (const clip of clips) {
    const tokens = tokenizeName(clip.name);
    const score = scoreClipTokens(tokens, sequences, exactTokens);
    if (score > bestScore) {
      bestScore = score;
      bestClip = clip;
    }
  }
  return bestClip;
}

const GRIP_TOKENS = ['hand', 'thumb', 'index', 'middle', 'ring', 'pinky', 'finger', 'grip'];
const HAIR_TOKENS = ['hair', 'pony', 'braid', 'bun', 'strand', 'bangs'];
const FACIAL_TOKENS = ['jaw', 'mouth', 'lip', 'eye', 'eyelid', 'brow', 'cheek', 'nose', 'face'];

function hasAnyToken(lower: string, tokens: readonly string[]): boolean {
  return tokens.some((tok) => lower.includes(tok));
}

function classifyTrackCategory(
  nodeName: string,
  propertyPath: string,
): 'facial' | 'hair' | 'grip' | 'body' {
  const lowerProp = propertyPath.toLowerCase();
  const lowerNode = nodeName.toLowerCase();
  if (lowerProp.startsWith('morphtargetinfluences') || hasAnyToken(lowerNode, FACIAL_TOKENS)) {
    return 'facial';
  }
  if (hasAnyToken(lowerNode, HAIR_TOKENS)) {
    return 'hair';
  }
  if (hasAnyToken(lowerNode, GRIP_TOKENS)) {
    return 'grip';
  }
  return 'body';
}

function stripNodePrefixes(name: string): string {
  const sep = Math.max(name.lastIndexOf('/'), name.lastIndexOf('|'));
  const leaf = sep >= 0 ? name.slice(sep + 1) : name;
  return leaf.replace(/^mixamorig[:_]?/i, '');
}

interface NodeLookupMaps {
  readonly exact: Map<string, THREE.Object3D>;
  readonly stripped: Map<string, THREE.Object3D>;
  readonly lower: Map<string, THREE.Object3D>;
  readonly morphExact: Map<string, THREE.Mesh>;
  readonly morphStripped: Map<string, THREE.Mesh>;
  readonly morphLower: Map<string, THREE.Mesh>;
}

function buildRigNodeLookup(rigRoot: THREE.Object3D): NodeLookupMaps {
  const exact = new Map<string, THREE.Object3D>();
  const stripped = new Map<string, THREE.Object3D>();
  const lower = new Map<string, THREE.Object3D>();
  const morphExact = new Map<string, THREE.Mesh>();
  const morphStripped = new Map<string, THREE.Mesh>();
  const morphLower = new Map<string, THREE.Mesh>();

  rigRoot.traverse((obj) => {
    if (!obj.name) return;
    if (!exact.has(obj.name)) exact.set(obj.name, obj);
    const clean = stripNodePrefixes(obj.name);
    if (clean && !stripped.has(clean)) stripped.set(clean, obj);
    const low = clean.toLowerCase();
    if (low && !lower.has(low)) lower.set(low, obj);

    if (
      'isMesh' in obj &&
      (obj as { isMesh?: unknown }).isMesh === true &&
      Array.isArray((obj as THREE.Mesh).morphTargetInfluences)
    ) {
      const mesh = obj as THREE.Mesh;
      if (!morphExact.has(mesh.name)) morphExact.set(mesh.name, mesh);
      if (clean && !morphStripped.has(clean)) morphStripped.set(clean, mesh);
      if (low && !morphLower.has(low)) morphLower.set(low, mesh);
    }
  });

  return { exact, stripped, lower, morphExact, morphStripped, morphLower };
}

function splitTrackName(trackName: string): { readonly nodeName: string; readonly propertyPath: string } | null {
  const morphIdx = trackName.indexOf('.morphTargetInfluences');
  if (morphIdx > 0) {
    return {
      nodeName: trackName.slice(0, morphIdx),
      propertyPath: trackName.slice(morphIdx + 1),
    };
  }
  const lastDot = trackName.lastIndexOf('.');
  if (lastDot <= 0 || lastDot >= trackName.length - 1) return null;
  return {
    nodeName: trackName.slice(0, lastDot),
    propertyPath: trackName.slice(lastDot + 1),
  };
}

function resolveTargetNodeName(
  rawNodeName: string,
  propertyPath: string,
  lookup: NodeLookupMaps,
): string | null {
  const clean = stripNodePrefixes(rawNodeName);
  const low = clean.toLowerCase();
  const isMorph = propertyPath.toLowerCase().startsWith('morphtargetinfluences');

  if (isMorph) {
    const morphHit =
      lookup.morphExact.get(rawNodeName) ??
      lookup.morphStripped.get(clean) ??
      lookup.morphLower.get(low) ??
      null;
    if (morphHit) return morphHit.name;
    return null;
  }

  const nodeHit =
    lookup.exact.get(rawNodeName) ??
    lookup.stripped.get(clean) ??
    lookup.lower.get(low) ??
    null;
  return nodeHit ? nodeHit.name : null;
}

function extractContactBeats(sourceClip: THREE.AnimationClip, durationSec: number): readonly number[] {
  const userData = (sourceClip as { userData?: Record<string, unknown> }).userData;
  const rawBeats = userData?.['contactBeats'];
  if (!Array.isArray(rawBeats)) return [];
  const valid: number[] = [];
  for (const item of rawBeats) {
    if (typeof item === 'number' && Number.isFinite(item)) {
      valid.push(Math.max(0, Math.min(durationSec, item)));
    }
  }
  valid.sort((a, b) => a - b);
  return valid;
}

export function bindActionClipToRig(
  sourceClip: THREE.AnimationClip,
  rigRoot: THREE.Object3D,
): BoundActionClip | null {
  const lookup = buildRigNodeLookup(rigRoot);
  const tracks: THREE.KeyframeTrack[] = [];
  let body = 0;
  let grip = 0;
  let hair = 0;
  let facial = 0;

  for (const sourceTrack of sourceClip.tracks) {
    const parsed = splitTrackName(sourceTrack.name);
    if (!parsed) continue;
    const resolvedName = resolveTargetNodeName(parsed.nodeName, parsed.propertyPath, lookup);
    if (!resolvedName) continue;

    const clonedTrack = sourceTrack.clone();
    clonedTrack.name = `${resolvedName}.${parsed.propertyPath}`;
    tracks.push(clonedTrack);

    const category = classifyTrackCategory(resolvedName, parsed.propertyPath);
    if (category === 'facial') facial += 1;
    else if (category === 'hair') hair += 1;
    else if (category === 'grip') grip += 1;
    else body += 1;
  }

  if (tracks.length === 0) {
    return null;
  }

  const durationSec = Number.isFinite(sourceClip.duration) && sourceClip.duration > 0
    ? sourceClip.duration
    : Math.max(
        0.1,
        ...tracks.map((t) => (t.times.length > 0 ? (t.times[t.times.length - 1] ?? 0) : 0)),
      );

  const boundClip = new THREE.AnimationClip(sourceClip.name || 'action', durationSec, tracks);
  const contactBeatsSec = extractContactBeats(sourceClip, durationSec);

  return {
    clip: boundClip,
    durationSec,
    contactBeatsSec,
    preservedTracks: {
      body,
      grip,
      hair,
      facial,
      total: tracks.length,
    },
  };
}
