import type { TownSceneDescriptor } from '@coqui/town-scenes';
import { FAMILY_HOUSE_FRONT_PORCH_BINDINGS } from '../src/porch-bindings.ts';

/**
 * Two ways the front porch can be authored in `@coqui/town-scenes`:
 * - `current`: whatever the scene says today (the four bound props are not interactive and have no
 *   `touchAreaId`);
 * - `interactive`: a patched COPY where every bound prop has its own unique `touchAreaId` and is
 *   interactive, which is what the town-scenes request asks for. town-scenes itself is not edited.
 * Tests mock `getTownScene` through `applyPorchMode`, so the feature code sees either one.
 */
export type PorchMode = 'current' | 'interactive';

export const porchMode: { value: PorchMode } = { value: 'current' };

const ANCHOR_IDS: ReadonlySet<string> = new Set(
  FAMILY_HOUSE_FRONT_PORCH_BINDINGS.map((binding) => binding.sceneAnchorPropId),
);

export function applyPorchMode(scene: TownSceneDescriptor | null): TownSceneDescriptor | null {
  if (scene === null || porchMode.value === 'current') return scene;
  return {
    ...scene,
    props: scene.props.map((prop) =>
      ANCHOR_IDS.has(prop.id)
        ? { ...prop, touchAreaId: `ta_probe_${prop.id}`, interactive: true }
        : prop,
    ),
  };
}
