import type { TownStageSnapshot } from '@coqui/contracts';
import {
  FAMILY_HOUSE_CAST,
  isDressedPresetBody,
  normalizeGearIds,
  resolveCharacterBodyModelId,
  resolveCharacterHairModelId,
} from './character-models.ts';
import type { StageSceneDescriptor } from './types.ts';

type StageActorView = TownStageSnapshot['actors'][number];

export interface ResolvedActorModelSpec {
  readonly bodyModelId: string | null;
  readonly hairModelId: string | null;
  readonly hairColorId: string | null;
  /** Normalized wearable ids: one per kind, sorted. */
  readonly gearIds: readonly string[];
}

const FROG_SPEC: ResolvedActorModelSpec = {
  bodyModelId: 'ani_coqui', hairModelId: null, hairColorId: null, gearIds: [],
};

/**
 * Resolve which body, hair and gear an actor wears. Precedence:
 * the frog first, then a player's saved look, then a stable cast ID in any
 * room (scene anchor body/hair model, cast hair colour and gear), then
 * other NPCs by anchor and appearance. Dressed workshop presets never get a
 * separate hair model because their GLB already contains hair.
 */
export function resolveActorModelSpec(
  view: StageActorView,
  descriptor: StageSceneDescriptor,
): ResolvedActorModelSpec {
  const appearance = view.appearance;
  if (view.id === 'coqui_mascota' || appearance?.bodyId === 'ani_coqui') return FROG_SPEC;
  const fromAppearance = (): ResolvedActorModelSpec => ({
    bodyModelId: resolveCharacterBodyModelId(appearance?.bodyId),
    hairModelId: resolveCharacterHairModelId(appearance?.hairId),
    hairColorId: appearance?.hairColorId ?? null,
    gearIds: normalizeGearIds(appearance?.gearIds),
  });
  let spec: ResolvedActorModelSpec;
  if (view.kind === 'player' && appearance) {
    spec = fromAppearance();
  } else if (view.kind === 'npc') {
    const anchor = descriptor.npcs.find((n) => n.npcId === view.id || n.id === view.id);
    const cast = Object.hasOwn(FAMILY_HOUSE_CAST, view.id) ? FAMILY_HOUSE_CAST[view.id] : undefined;
    if (cast) {
      spec = {
        bodyModelId: resolveCharacterBodyModelId(anchor?.bodyModelId)
          ?? resolveCharacterBodyModelId(appearance?.bodyId)
          ?? resolveCharacterBodyModelId(cast.bodyModelId),
        hairModelId: resolveCharacterHairModelId(anchor ? anchor.hairModelId : cast.hairModelId),
        hairColorId: cast.hairColorId,
        gearIds: normalizeGearIds(cast.gearIds),
      };
    } else if (anchor) {
      spec = {
        bodyModelId: resolveCharacterBodyModelId(anchor.bodyModelId),
        hairModelId: resolveCharacterHairModelId(anchor.hairModelId),
        hairColorId: anchor.hairTokenId,
        gearIds: normalizeGearIds(appearance?.gearIds),
      };
    } else {
      spec = appearance
        ? fromAppearance()
        : { bodyModelId: null, hairModelId: null, hairColorId: null, gearIds: [] };
    }
  } else {
    spec = appearance
      ? fromAppearance()
      : { bodyModelId: null, hairModelId: null, hairColorId: null, gearIds: [] };
  }
  return isDressedPresetBody(spec.bodyModelId) ? { ...spec, hairModelId: null } : spec;
}

/**
 * Cache key for a built rig. Gear is its own segment (sorted, deduplicated),
 * so a different gear set rebuilds the actor but reordering it never does.
 */
export function actorRigSignature(
  view: StageActorView,
  spec: ResolvedActorModelSpec,
  hasBodyGltf: boolean,
  hasHairGltf: boolean,
): string {
  const hairColorKey = spec.hairColorId ?? 'default';
  const gearKey = spec.gearIds.join(',');
  const a = view.appearance;
  const look = a ? [a.primaryColorId, a.accentColorId, a.skinToneId].join(':') : '';
  if (hasBodyGltf) {
    return `glb:${spec.bodyModelId ?? ''}:${hasHairGltf ? (spec.hairModelId ?? '') : 'nohair'}:${hairColorKey}:${gearKey}:${look}`;
  }
  const fields = a
    ? `${a.sex}:${a.bodyId}:${a.hairId}:${a.hairColorId}:${look}`
    : `${spec.bodyModelId ?? 'npc'}:${spec.hairModelId ?? 'none'}:${hairColorKey}`;
  return `fallback:${fields}:${hairColorKey}:${gearKey}`;
}
