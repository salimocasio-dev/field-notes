import type { TownPoint, TownStageSnapshot } from '@coqui/contracts';
import { boundPropAtLayoutPoint, getTownScene } from '@coqui/town-stage';
import { familyHouseBindingTargets } from './family-house-targets.ts';

export { BOUND_PROP_TAP_BODY_REACH, BOUND_PROP_TAP_MARGIN } from '@coqui/town-stage';

/**
 * Interim until the porch props are interactive in the scene: the stage then reports a floor point
 * for a tap on them. Returns the stage id of the bound prop that point belongs to, so the tap acts
 * on the target instead of walking. The feature says which of the scene's props its targets are
 * drawn as, by id; the stage says which of them owns the floor point (see
 * `boundPropAtLayoutPoint`).
 */
export function boundPropAtPoint(snapshot: TownStageSnapshot, point: TownPoint): string | null {
  const scene = snapshot.roomId !== null ? getTownScene(snapshot.roomId) : null;
  const bound = familyHouseBindingTargets(snapshot.roomId).flatMap((binding) =>
    binding.sceneAnchorPropId === undefined ? [] : [{ propId: binding.sceneAnchorPropId }],
  );
  return boundPropAtLayoutPoint(scene, snapshot, point, bound);
}
