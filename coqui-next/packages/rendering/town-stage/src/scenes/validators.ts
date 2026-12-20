import { SPOT_RESOURCE_MAX_CAPACITY, validateSpotResourceCatalog } from '@coqui/contracts';
import { sceneSmartSpotCatalog } from '../scene-layout.ts';
import {
  HELD_PROP_MAX_TRIANGLES,
  MOBILE_SCENE_GUARDRAILS,
  MODEL_CATALOG,
  PLAYER_MAX_BODY_HAIR_TRIANGLES,
} from './model-catalog.ts';
import {
  AVATAR_RADIUS,
  findPath,
  hasClearLineOfSight,
  pointBlocked,
  runDisconnectedBarrierCheck,
} from '../pathfinding.ts';
import {
  AMBIENT_VERBS,
  type AssetBudgetIssue,
  type AssetBudgetModelUsage,
  type AssetBudgetReport,
  type AssetBudgetValidationResult,
  type ModelAssetEntry,
  type SceneValidationResult,
  type SpatialValidationIssue,
  type SpatialValidationResult,
  type TownSceneDescriptor,
  type Vec3,
  type WorldBox3,
} from './types.ts';

function isFiniteVec3(v: Vec3): boolean {
  return Number.isFinite(v.x) && Number.isFinite(v.y) && Number.isFinite(v.z);
}

function isValidBox3(b: WorldBox3): boolean {
  return (
    Number.isFinite(b.minX) &&
    Number.isFinite(b.minY) &&
    Number.isFinite(b.minZ) &&
    Number.isFinite(b.maxX) &&
    Number.isFinite(b.maxY) &&
    Number.isFinite(b.maxZ) &&
    b.maxX - b.minX > 1e-4 &&
    b.maxY - b.minY > 1e-4 &&
    b.maxZ - b.minZ > 1e-4
  );
}

function checkUniqueIds(
  sceneId: string,
  label: string,
  ids: readonly string[],
  issues: SpatialValidationIssue[],
): void {
  const seen = new Set<string>();
  for (const id of ids) {
    if (seen.has(id)) {
      issues.push({
        code: 'E_DUPLICATE_ID',
        sceneId,
        targetId: id,
        message: `Duplicate ${label} id "${id}" in scene "${sceneId}".`,
      });
    }
    seen.add(id);
  }
}

function checkReachableTarget(
  scene: TownSceneDescriptor,
  targetId: string,
  pt: Vec3,
  issues: SpatialValidationIssue[],
): void {
  if (!isFiniteVec3(pt)) {
    issues.push({
      code: 'E_INVALID_BOUNDS',
      sceneId: scene.id,
      targetId,
      message: `Target "${targetId}" has non-finite walkTo/arrival coordinates.`,
    });
    return;
  }
  if (pointBlocked(pt.x, pt.z, scene.walkBounds, scene.obstacles, AVATAR_RADIUS)) {
    issues.push({
      code: 'E_UNREACHABLE_TARGET',
      sceneId: scene.id,
      targetId,
      message: `Target "${targetId}" (${pt.x.toFixed(2)}, ${pt.z.toFixed(2)}) lacks ${String(AVATAR_RADIUS)}m obstacle/wall clearance.`,
    });
    return;
  }
  const path = findPath(scene.spawn, pt, scene.walkBounds, scene.obstacles);
  if (!path.reachable || path.points.length === 0) {
    issues.push({
      code: 'E_UNREACHABLE_TARGET',
      sceneId: scene.id,
      targetId,
      message: `Target "${targetId}" (${pt.x.toFixed(2)}, ${pt.z.toFixed(2)}) is unreachable via A* from spawn.`,
    });
    return;
  }
  const last = path.points[path.points.length - 1];
  if (last === undefined || Math.hypot(last.x - pt.x, last.z - pt.z) > 0.05) {
    issues.push({
      code: 'E_UNREACHABLE_TARGET',
      sceneId: scene.id,
      targetId,
      message: `Path to "${targetId}" did not reach exact target point.`,
    });
    return;
  }
  let prev = scene.spawn;
  for (let i = 0; i < path.points.length; i += 1) {
    const segPt = path.points[i];
    if (
      segPt === undefined ||
      !hasClearLineOfSight(prev, segPt, scene.walkBounds, scene.obstacles, AVATAR_RADIUS)
    ) {
      issues.push({
        code: 'E_UNREACHABLE_TARGET',
        sceneId: scene.id,
        targetId,
        message: `Path segment ${String(i)} to "${targetId}" violates ${String(AVATAR_RADIUS)}m clearance.`,
      });
      return;
    }
    prev = segPt;
  }
}

/** Why `pt` is not inside walkBounds, clear of every static obstacle and reachable from spawn; null when it is. */
function staticSpotProblem(scene: TownSceneDescriptor, pt: Vec3): string | null {
  const staticObstacles = scene.obstacles.filter((ob) => ob.dynamicActorId === undefined);
  if (!isFiniteVec3(pt) || !isFiniteVec3(scene.spawn)) return 'has non-finite coordinates';
  if (pointBlocked(pt.x, pt.z, scene.walkBounds, staticObstacles, AVATAR_RADIUS)) {
    return `(${pt.x.toFixed(2)}, ${pt.z.toFixed(2)}) is outside walkBounds or within ${String(AVATAR_RADIUS)}m of a static obstacle`;
  }
  const path = findPath(scene.spawn, pt, scene.walkBounds, staticObstacles);
  const last = path.points[path.points.length - 1];
  if (!path.reachable || last === undefined || Math.hypot(last.x - pt.x, last.z - pt.z) > 0.05) {
    return `(${pt.x.toFixed(2)}, ${pt.z.toFixed(2)}) is unreachable from spawn`;
  }
  return null;
}

/** Living Town layout rules: dynamic obstacle links, Smart Spots and stand-spot reach places. */
function checkLivingTownLayout(scene: TownSceneDescriptor, issues: SpatialValidationIssue[]): void {
  const add = (
    code: SpatialValidationIssue['code'],
    targetId: string,
    message: string,
  ): void => {
    issues.push({ code, sceneId: scene.id, targetId, message });
  };

  for (const ob of scene.obstacles) {
    if (ob.dynamicActorId === undefined) continue;
    const linked = scene.npcs.some((n) => n.npcId === ob.dynamicActorId && n.obstacleId === ob.id);
    if (!linked) {
      add('E_DYNAMIC_OBSTACLE_UNLINKED', ob.id, `Obstacle "${ob.id}" names npc "${ob.dynamicActorId}" but no npc anchor with that npcId points at it.`);
    }
  }
  for (const npc of scene.npcs) {
    if (npc.obstacleId === undefined) continue;
    const box = scene.obstacles.find((ob) => ob.id === npc.obstacleId);
    if (box === undefined || box.dynamicActorId !== npc.npcId) {
      add('E_DYNAMIC_OBSTACLE_UNLINKED', npc.id, `Npc "${npc.id}" points at obstacle "${npc.obstacleId}" which is missing or lacks dynamicActorId "${npc.npcId}".`);
    }
  }

  const smartSpots = Object.values(scene.smartSpots ?? {});
  const standIds = Object.keys(scene.standSpots ?? {});
  const seen = new Set<string>([...Object.keys(scene.spots), ...standIds]);
  const capacities = new Map<string, number>();
  for (const spot of smartSpots) {
    if (seen.has(spot.id)) {
      add('E_DUPLICATE_ID', spot.id, `Smart spot id "${spot.id}" is already a spot or stand spot id in scene "${scene.id}".`);
    }
    seen.add(spot.id);
    if (!Number.isSafeInteger(spot.capacity) || spot.capacity < 1 || spot.capacity > SPOT_RESOURCE_MAX_CAPACITY) {
      add('E_SMART_SPOT_INVALID', spot.id, `Smart spot "${spot.id}" capacity must be a safe integer in [1, ${String(SPOT_RESOURCE_MAX_CAPACITY)}].`);
    }
    for (const verb of spot.verbs) {
      if (!AMBIENT_VERBS.some((known) => known === verb)) {
        add('E_SMART_SPOT_INVALID', spot.id, `Smart spot "${spot.id}" has unknown verb "${verb}".`);
      }
    }
    const known = capacities.get(spot.resourceId);
    if (known !== undefined && known !== spot.capacity) {
      add('E_SMART_SPOT_INVALID', spot.id, `Smart spot "${spot.id}" capacity ${String(spot.capacity)} differs from another alias of resource "${spot.resourceId}" (${String(known)}).`);
    }
    capacities.set(spot.resourceId, spot.capacity);
    const problem = staticSpotProblem(scene, spot.position);
    if (problem !== null) add('E_SMART_SPOT_BLOCKED', spot.id, `Smart spot "${spot.id}" ${problem}.`);
  }
  for (const stand of Object.values(scene.standSpots ?? {})) {
    if (stand.reachSpotId === undefined) continue;
    const reach = scene.standSpots?.[stand.reachSpotId];
    if (reach === undefined) {
      add('E_REACH_SPOT_BLOCKED', stand.id, `Stand spot "${stand.id}" names reach spot "${stand.reachSpotId}", which does not exist.`);
      continue;
    }
    const problem = staticSpotProblem(scene, reach.position);
    if (problem !== null) add('E_REACH_SPOT_BLOCKED', reach.id, `Reach spot "${reach.id}" of "${stand.id}" ${problem}.`);
  }
  for (const problem of validateSpotResourceCatalog(sceneSmartSpotCatalog(scene))) {
    add('E_SMART_SPOT_INVALID', scene.id, `Smart spot catalog of "${scene.id}": ${problem}.`);
  }
}

export function validateSceneSpatialLayout(
  scene: TownSceneDescriptor,
): SpatialValidationResult {
  const issues: SpatialValidationIssue[] = [];

  if (!runDisconnectedBarrierCheck()) {
    issues.push({
      code: 'E_BARRIER_CHECK_FAILED',
      sceneId: scene.id,
      message: 'Pathfinding disconnected barrier self-check failed.',
    });
  }

  const { walkBounds } = scene;
  if (
    !Number.isFinite(walkBounds.minX) ||
    !Number.isFinite(walkBounds.maxX) ||
    !Number.isFinite(walkBounds.minZ) ||
    !Number.isFinite(walkBounds.maxZ) ||
    walkBounds.minX >= walkBounds.maxX ||
    walkBounds.minZ >= walkBounds.maxZ
  ) {
    issues.push({
      code: 'E_INVALID_BOUNDS',
      sceneId: scene.id,
      message: `Invalid walkBounds in scene "${scene.id}".`,
    });
  }

  if (!isFiniteVec3(scene.spawn)) {
    issues.push({
      code: 'E_INVALID_BOUNDS',
      sceneId: scene.id,
      message: `Non-finite spawn in scene "${scene.id}".`,
    });
  }

  for (const ob of scene.obstacles) {
    if (
      !Number.isFinite(ob.minX) ||
      !Number.isFinite(ob.maxX) ||
      !Number.isFinite(ob.minZ) ||
      !Number.isFinite(ob.maxZ) ||
      ob.minX >= ob.maxX ||
      ob.minZ >= ob.maxZ
    ) {
      issues.push({
        code: 'E_INVALID_BOUNDS',
        sceneId: scene.id,
        targetId: ob.id,
        message: `Invalid obstacle bounds for "${ob.id}".`,
      });
    }
  }

  checkUniqueIds(
    scene.id,
    'obstacle',
    scene.obstacles.map((o) => o.id),
    issues,
  );
  checkUniqueIds(
    scene.id,
    'doorway',
    scene.doorways.map((d) => d.id),
    issues,
  );
  checkUniqueIds(
    scene.id,
    'prop',
    scene.props.map((p) => p.id),
    issues,
  );
  checkUniqueIds(
    scene.id,
    'npc',
    scene.npcs.map((n) => n.id),
    issues,
  );

  const touchIds: string[] = [];
  for (const p of scene.props) {
    if (p.touchAreaId !== null) touchIds.push(p.touchAreaId);
  }
  for (const d of scene.doorways) {
    if (d.touchAreaId !== undefined) touchIds.push(d.touchAreaId);
  }
  checkUniqueIds(scene.id, 'touchArea', touchIds, issues);

  const floorObs = scene.obstacles.filter((o) => o.surfaceGroup === undefined);
  for (let i = 0; i < floorObs.length; i += 1) {
    for (let j = i + 1; j < floorObs.length; j += 1) {
      const a = floorObs[i];
      const b = floorObs[j];
      if (a === undefined || b === undefined) continue;
      const overlapX = Math.min(a.maxX, b.maxX) - Math.max(a.minX, b.minX);
      const overlapZ = Math.min(a.maxZ, b.maxZ) - Math.max(a.minZ, b.minZ);
      if (overlapX > 1e-6 && overlapZ > 1e-6) {
        issues.push({
          code: 'E_SPATIAL_OVERLAP',
          sceneId: scene.id,
          targetId: `${a.id}:${b.id}`,
          message: `Floor obstacles "${a.id}" and "${b.id}" overlap (${overlapX.toFixed(2)}m x ${overlapZ.toFixed(2)}m).`,
        });
      }
    }
  }

  for (let i = 0; i < scene.props.length; i += 1) {
    for (let j = i + 1; j < scene.props.length; j += 1) {
      const a = scene.props[i];
      const b = scene.props[j];
      if (
        a === undefined ||
        b === undefined ||
        a.surfaceGroup === undefined ||
        a.surfaceGroup !== b.surfaceGroup
      ) {
        continue;
      }
      const overlapX = Math.min(a.bounds3d.maxX, b.bounds3d.maxX) - Math.max(a.bounds3d.minX, b.bounds3d.minX);
      const overlapY = Math.min(a.bounds3d.maxY, b.bounds3d.maxY) - Math.max(a.bounds3d.minY, b.bounds3d.minY);
      const overlapZ = Math.min(a.bounds3d.maxZ, b.bounds3d.maxZ) - Math.max(a.bounds3d.minZ, b.bounds3d.minZ);
      if (overlapX > 0.02 && overlapY > 0.02 && overlapZ > 0.02) {
        issues.push({
          code: 'E_SURFACE_OVERLAP',
          sceneId: scene.id,
          targetId: `${a.id}:${b.id}`,
          message: `Props "${a.id}" and "${b.id}" on surface "${a.surfaceGroup}" overlap in 3D (${overlapX.toFixed(2)}m x ${overlapY.toFixed(2)}m x ${overlapZ.toFixed(2)}m).`,
        });
      }
    }
  }

  for (const d of scene.doorways) {
    if (!isValidBox3(d.hitBox)) {
      issues.push({
        code: 'E_INVALID_HITBOX',
        sceneId: scene.id,
        targetId: d.id,
        message: `Doorway "${d.id}" has degenerate or non-finite hitBox.`,
      });
    }
  }

  for (const p of scene.props) {
    if (!isValidBox3(p.hitBox) || !isValidBox3(p.bounds3d)) {
      issues.push({
        code: 'E_INVALID_HITBOX',
        sceneId: scene.id,
        targetId: p.id,
        message: `Prop "${p.id}" has degenerate or non-finite hitBox/bounds3d.`,
      });
    }
  }

  const spawnBlocked =
    isFiniteVec3(scene.spawn) &&
    pointBlocked(scene.spawn.x, scene.spawn.z, scene.walkBounds, scene.obstacles, AVATAR_RADIUS);
  if (spawnBlocked) {
    issues.push({
      code: 'E_SPAWN_BLOCKED',
      sceneId: scene.id,
      targetId: 'spawn',
      message: `Spawn (${scene.spawn.x.toFixed(2)}, ${scene.spawn.z.toFixed(2)}) is blocked or out of bounds.`,
    });
  }

  if (!spawnBlocked && isFiniteVec3(scene.spawn)) {
    for (const d of scene.doorways) {
      checkReachableTarget(scene, `${d.id}.walkTo`, d.walkTo, issues);
      checkReachableTarget(scene, `${d.id}.arrival`, d.arrival, issues);
    }
    for (const p of scene.props) {
      if (!p.interactive) continue;
      if (p.walkTo === null) {
        issues.push({
          code: 'E_UNREACHABLE_TARGET',
          sceneId: scene.id,
          targetId: p.id,
          message: `Interactive prop "${p.id}" is missing a walkTo point.`,
        });
      } else {
        checkReachableTarget(scene, p.id, p.walkTo, issues);
      }
    }
    for (const n of scene.npcs) {
      if (!n.interactive) continue;
      checkReachableTarget(scene, n.id, n.walkTo, issues);
    }
  }
  checkLivingTownLayout(scene, issues);

  return {
    ok: issues.length === 0,
    sceneId: scene.id,
    issues,
  };
}

export function validateSceneAssetBudget(
  scene: TownSceneDescriptor,
  catalog: Readonly<Record<string, ModelAssetEntry>> = MODEL_CATALOG,
): AssetBudgetValidationResult {
  const issues: AssetBudgetIssue[] = [];
  const { guardrails } = scene;

  if (
    !Number.isFinite(guardrails.maxDevicePixelRatio) ||
    guardrails.maxDevicePixelRatio <= 0 ||
    guardrails.maxDevicePixelRatio > MOBILE_SCENE_GUARDRAILS.maxDevicePixelRatio ||
    guardrails.shadowMapEnabled ||
    guardrails.floatPmremEnabled ||
    guardrails.maxConcurrentGlbs <= 0 ||
    guardrails.maxConcurrentGlbs > MOBILE_SCENE_GUARDRAILS.maxConcurrentGlbs ||
    guardrails.maxTextureEdge <= 0 ||
    guardrails.maxTextureEdge > MOBILE_SCENE_GUARDRAILS.maxTextureEdge ||
    guardrails.maxVisibleTriangles <= 0 ||
    guardrails.maxVisibleTriangles > MOBILE_SCENE_GUARDRAILS.maxVisibleTriangles ||
    guardrails.maxDrawCalls <= 0 ||
    guardrails.maxDrawCalls > MOBILE_SCENE_GUARDRAILS.maxDrawCalls
  ) {
    issues.push({
      code: 'E_MOBILE_GUARDRAIL',
      sceneId: scene.id,
      message: `Scene "${scene.id}" guardrails violate mobile budgets (DPR<=1.5, shadows=false, floatPmrem=false, maxConcurrentGlbs<=6, maxTextureEdge<=512, maxVisibleTriangles<=50000, maxDrawCalls<=60).`,
    });
  }

  const counts = new Map<string, number>();
  const addRef = (modelId: string): void => {
    counts.set(modelId, (counts.get(modelId) ?? 0) + 1);
  };

  for (const prop of scene.props) {
    if (prop.modelId !== null) {
      addRef(prop.modelId);
    }
  }
  for (const npc of scene.npcs) {
    addRef(npc.bodyModelId);
    if (npc.hairModelId !== null) {
      addRef(npc.hairModelId);
    }
  }

  let sceneModelTriangles = 0;
  let modelDrawCalls = 0;
  let maxTextureEdgeUsed = 0;
  const models: AssetBudgetModelUsage[] = [];

  for (const [modelId, count] of [...counts.entries()].sort(([a], [b]) => a.localeCompare(b))) {
    const entry = Object.hasOwn(catalog, modelId) ? catalog[modelId] : undefined;
    if (entry === undefined) {
      issues.push({
        code: 'E_UNKNOWN_MODEL',
        sceneId: scene.id,
        modelId,
        message: `Unknown model "${modelId}" referenced in scene "${scene.id}".`,
      });
      continue;
    }

    if (entry.maxTextureEdge > MOBILE_SCENE_GUARDRAILS.maxTextureEdge) {
      issues.push({
        code: 'E_TEXTURE_BUDGET',
        sceneId: scene.id,
        modelId,
        message: `Model "${modelId}" texture edge ${String(entry.maxTextureEdge)}px exceeds ${String(MOBILE_SCENE_GUARDRAILS.maxTextureEdge)}px.`,
      });
    }

    if (scene.buildingId === 'family_house' && entry.pack !== 'starter') {
      issues.push({
        code: 'E_STARTER_PACK_VIOLATION',
        sceneId: scene.id,
        modelId,
        message: `Family House scene "${scene.id}" must use only starter pack models; found "${modelId}" (${entry.pack}).`,
      });
    }

    const totalTriangles = entry.triangles * count;
    sceneModelTriangles += totalTriangles;
    modelDrawCalls += entry.drawCalls * count;
    if (entry.maxTextureEdge > maxTextureEdgeUsed) {
      maxTextureEdgeUsed = entry.maxTextureEdge;
    }

    models.push({
      modelId,
      count,
      unitTriangles: entry.triangles,
      totalTriangles,
      pack: entry.pack,
      maxTextureEdge: entry.maxTextureEdge,
    });
  }

  const playerTriangles = PLAYER_MAX_BODY_HAIR_TRIANGLES;
  const heldPropTriangles = HELD_PROP_MAX_TRIANGLES;
  const estimatedArchitectureTriangles = scene.estimatedArchitectureTriangles;
  const totalVisibleTriangles =
    sceneModelTriangles + playerTriangles + heldPropTriangles + estimatedArchitectureTriangles;

  const estimatedDrawCalls =
    modelDrawCalls + 2 + 1 + scene.estimatedArchitectureDrawCalls;

  if (totalVisibleTriangles > MOBILE_SCENE_GUARDRAILS.maxVisibleTriangles) {
    issues.push({
      code: 'E_TRIANGLE_BUDGET',
      sceneId: scene.id,
      message: `Scene "${scene.id}" visible triangles ${String(totalVisibleTriangles)} exceed mobile limit ${String(MOBILE_SCENE_GUARDRAILS.maxVisibleTriangles)}.`,
    });
  }

  if (estimatedDrawCalls > MOBILE_SCENE_GUARDRAILS.maxDrawCalls) {
    issues.push({
      code: 'E_DRAW_CALL_BUDGET',
      sceneId: scene.id,
      message: `Scene "${scene.id}" estimated draw calls ${String(estimatedDrawCalls)} exceed mobile limit ${String(MOBILE_SCENE_GUARDRAILS.maxDrawCalls)}.`,
    });
  }

  const report: AssetBudgetReport = {
    sceneId: scene.id,
    sceneModelTriangles,
    playerTriangles,
    heldPropTriangles,
    estimatedArchitectureTriangles,
    totalVisibleTriangles,
    estimatedDrawCalls,
    maxTextureEdgeUsed,
    uniqueModelCount: models.length,
    models,
  };

  return {
    ok: issues.length === 0,
    sceneId: scene.id,
    report,
    issues,
  };
}

export function validateTownScene(
  scene: TownSceneDescriptor,
  catalog: Readonly<Record<string, ModelAssetEntry>> = MODEL_CATALOG,
): SceneValidationResult {
  const spatial = validateSceneSpatialLayout(scene);
  const budget = validateSceneAssetBudget(scene, catalog);
  return {
    ok: spatial.ok && budget.ok,
    sceneId: scene.id,
    spatial,
    budget,
    issues: [...spatial.issues, ...budget.issues],
  };
}
