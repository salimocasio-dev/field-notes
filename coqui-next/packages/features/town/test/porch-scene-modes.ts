import type { TownSceneDescriptor } from '@coqui/town-stage';
import { FAMILY_HOUSE_FRONT_PORCH_BINDINGS } from '../src/porch-bindings.ts';

/**
 * How the front porch is authored in `@coqui/town-stage`, as explicit fixtures built from the
 * authored scene (the scenes themselves are never edited; tests mock `getTownScene` through
 * `applyPorchMode`):
 * - `floor`: the four bound props are NOT interactive and have no `touchAreaId` (the stage can
 *   only report a floor point for a tap on them);
 * - `interactive`: each has its own unique `touchAreaId` and `interactive: true`;
 * - `authored`: the scene exactly as authored today, whatever its flags are (smoke tests only).
 */
export type PorchMode = 'authored' | 'floor' | 'interactive';

export const porchMode: { value: PorchMode } = { value: 'floor' };

const ANCHOR_IDS: ReadonlySet<string> = new Set(
  FAMILY_HOUSE_FRONT_PORCH_BINDINGS.map((binding) => binding.sceneAnchorPropId),
);

export function applyPorchMode(scene: TownSceneDescriptor | null): TownSceneDescriptor | null {
  if (scene === null || porchMode.value === 'authored') return scene;
  const interactive = porchMode.value === 'interactive';
  return {
    ...scene,
    props: scene.props.map((prop) => {
      if (!ANCHOR_IDS.has(prop.id)) return prop;
      return interactive
        ? { ...prop, touchAreaId: `ta_probe_${prop.id}`, interactive: true }
        : { ...prop, touchAreaId: null, interactive: false };
    }),
  };
}
