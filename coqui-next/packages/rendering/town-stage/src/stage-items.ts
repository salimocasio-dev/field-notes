import type {
  TownStageQuality,
  TownStageSnapshot,
  TownStageTarget,
} from '@coqui/contracts';
import * as THREE from 'three';
import { prepareMeshForBvh } from './bvh-raycast.ts';
import { resolveFamilyHouseRoomKey } from './family-house/index.ts';
import { DisposableRegistry } from './materials.ts';
import { layoutPointToWorld, projectTargetToScreen } from './raycast.ts';
import type { ActorState } from './stage-helpers.ts';
import type { RiggedCharacter } from './rigging.ts';
import type { BuiltPropEntry, BuiltScene } from './room-builder.ts';
import { buildProceduralPropVisual } from './sculpts.ts';
import {
  apertureDoorwayViews,
  resolveItemExplicitWorldPosition,
  resolveItemWorldPosition,
  shutterApertureHighlighted,
} from './snapshot-symbols.ts';
import {
  getUserData,
  HITBOX_LAYER,
  isMesh,
  isSkinnedMesh,
  type StageBudgetStats,
  type StageSceneDescriptor,
  type StageScenePropPlacement,
  type StageScreenProjection,
  type StageVec3,
  type ThreeTownStagePaletteOverrides,
  type ThreeTownStageRendererAdapter,
} from './types.ts';

export interface DynamicItemEntry {
  readonly id: string;
  readonly group: THREE.Group;
  readonly hitProxy: THREE.Mesh;
  readonly registry: DisposableRegistry;
  position: StageVec3;
}

function isRefillableDrink(placementId: string): boolean {
  return placementId === 'front_water' || placementId === 'front_juice';
}

export function isPorchVessel(id: string): boolean {
  return id === 'front_drinking_glass' || isRefillableDrink(id);
}

export function isRefillableProp(placementId: string): boolean {
  return isRefillableDrink(placementId) || placementId === 'kitchen_banana';
}

export function syncPropHitTargets(
  prop: BuiltScene['props'][number],
  targetId: string,
  hitDisabled: boolean,
  state?: TownStageSnapshot['items'][number]['state'],
): void {
  const target: TownStageTarget = { kind: 'item', id: targetId };
  const data = getUserData(prop.hitProxy);
  data['stageTarget'] = target;
  data['hitDisabled'] = hitDisabled;
  if (prop.spec.id === 'front_window') {
    data['windowHidden'] = hitDisabled;
    data['hitDisabled'] = hitDisabled || data['windowOpen'] === true;
    data['hitPriority'] = state === 'highlighted' ? 5 : 3;
  }
  if (prop.spec.surfaceGroup === 'front_bistro_table' || prop.spec.id === 'front_bistro_table') {
    // Expand bound drinks only. Keep the bare table and unbound props on
    // their authored footprints when the host asks for the table itself.
    data['bistroTarget'] = state !== undefined;
    if (isRefillableDrink(prop.spec.id)) {
      const proxy = prop.hitProxy;
      proxy.scale.setScalar(1);
      if (state !== undefined && !hitDisabled && proxy.geometry instanceof THREE.BoxGeometry) {
        const { width, height, depth } = proxy.geometry.parameters;
        proxy.scale.set(Math.max(1, 0.68 / width), Math.max(1, 0.58 / height), Math.max(1, 0.42 / depth));
      }
    }
  }
  prop.group.traverse((obj) => {
    if (!isMesh(obj) || isSkinnedMesh(obj) || obj === prop.hitProxy) return;
    if (!obj.layers.isEnabled(HITBOX_LAYER)) return;
    const ud = getUserData(obj);
    ud['stageTarget'] = target;
    ud['hitDisabled'] = hitDisabled;
  });
}

const FAMILY_HOUSE_ITEM_PROP_ALIASES: Readonly<Record<string, string>> = {
  porch_water_glass_full: 'front_water',
  porch_juice_glass_full: 'front_juice',
  porch_shutters: 'front_window',
  porch_side_table: 'front_bistro_table',
  plant_big_planter: 'decor_porch_plant',
  plant_small_pot_1: 'decor_street_planter_l',
  plant_small_pot_2: 'decor_street_planter_r',
  bathroom_sink: 'bath_vanity_sink',
  patio_flowers: 'patio_flower_prop',
  patio_ball_big: 'patio_ball_prop',
  living_table: 'living_coffee_table_prop',
  living_sofa: 'living_sofa_prop',
  living_chair: 'living_chair_prop',
  bedroom_bed: 'bedroom_bed_prop',
  kitchen_guineo: 'kitchen_banana',
};

const SURFACE_PLACED_DYNAMIC_ITEMS = new Set<string>([
  'living_empty_glass',
  'porch_umbrella',
]);

export function resolveStagePropEntry(
  builtScene: BuiltScene,
  descriptor: StageSceneDescriptor,
  itemId: string,
  options: { readonly allowInactiveAlias?: boolean } = {},
): { readonly prop: BuiltPropEntry; readonly isAliasOrLink: boolean } | null {
  const direct = builtScene.propsById.get(itemId);
  if (direct) {
    return { prop: direct, isAliasOrLink: false };
  }
  if (SURFACE_PLACED_DYNAMIC_ITEMS.has(itemId)) {
    return null;
  }
  const allowInactive = options.allowInactiveAlias === true;
  const linkedId = descriptor.interactionAnchors?.[itemId]?.linkedPlacementId;
  if (linkedId) {
    const linked = builtScene.propsById.get(linkedId);
    if (linked && (allowInactive || linked.resolvedTargetId === itemId)) {
      return { prop: linked, isAliasOrLink: true };
    }
  }
  const aliasId = FAMILY_HOUSE_ITEM_PROP_ALIASES[itemId];
  if (aliasId) {
    const aliased = builtScene.propsById.get(aliasId);
    if (aliased && (allowInactive || aliased.resolvedTargetId === itemId)) {
      return { prop: aliased, isAliasOrLink: true };
    }
  }
  return null;
}

export function resolveDynamicDimensions(itemId: string): readonly [number, number, number] {
  const key = itemId.toLowerCase();
  if (key.includes('glass') || key.includes('vaso') || key.includes('cup')) {
    return [0.14, 0.22, 0.14];
  }
  if (key.includes('umbrella') || key.includes('sombrilla') || key.includes('paraguas')) {
    return [0.24, 0.72, 0.24];
  }
  if (
    key.includes('flower') ||
    key.includes('flor') ||
    key.includes('plant') ||
    key.includes('planter') ||
    key.includes('pot')
  ) {
    return [0.42, 0.56, 0.42];
  }
  return [0.36, 0.42, 0.36];
}

function createProceduralDynamicItemVisual(
  itemId: string,
  descriptor: StageSceneDescriptor,
  reg: DisposableRegistry,
  shadowsEnabled: boolean,
  paletteOverrides?: ThreeTownStagePaletteOverrides,
): THREE.Group {
  const [w, h, d] = resolveDynamicDimensions(itemId);
  const spec: StageScenePropPlacement = {
    id: itemId,
    touchAreaId: itemId,
    itemId,
    modelId: null,
    displayKind: 'custom_sculpt',
    position: { x: 0, y: 0, z: 0 },
    rotationY: 0,
    bounds3d: {
      minX: -w * 0.5,
      minY: 0,
      minZ: -d * 0.5,
      maxX: w * 0.5,
      maxY: h,
      maxZ: d * 0.5,
    },
    hitBox: {
      minX: -Math.max(0.24, w * 0.6),
      minY: 0,
      minZ: -Math.max(0.24, d * 0.6),
      maxX: Math.max(0.24, w * 0.6),
      maxY: Math.max(0.35, h),
      maxZ: Math.max(0.24, d * 0.6),
    },
    walkTo: null,
    faceTarget: { x: 0, y: h * 0.5, z: 0 },
    interactive: true,
  };
  const visual = buildProceduralPropVisual(
    spec,
    false,
    reg,
    paletteOverrides,
    descriptor.shell,
  );
  visual.traverse((child) => {
    getUserData(child)['hitDisabled'] = true;
    if (isMesh(child)) {
      child.castShadow = shadowsEnabled;
      child.receiveShadow = shadowsEnabled;
    }
  });
  return visual;
}

export function reconcileItemsState(
  scene: THREE.Scene,
  builtScene: BuiltScene,
  descriptor: StageSceneDescriptor,
  snapshot: TownStageSnapshot,
  dynamicItems: Map<string, DynamicItemEntry>,
  shadowsEnabled = false,
  paletteOverrides?: ThreeTownStagePaletteOverrides,
  hiddenHeldPropIds?: ReadonlySet<string>,
  actors?: ReadonlyMap<string, { readonly rig: RiggedCharacter }>,
) {
  const seenDynamic = new Set<string>();
  const seenProps = new Set<BuiltScene['props'][number]>();
  let guidedPos: StageVec3 | null = null;
  let guidedFloorY = 0.03;
  let guidedTarget: Exclude<TownStageTarget, { kind: 'point' }> | undefined;
  const actorPrefix = 'guide:actor:';

  for (const itemView of snapshot.items) {
    if (itemView.id.startsWith(actorPrefix)) {
      const id = itemView.id.slice(actorPrefix.length);
      const actor = actors?.get(id);
      if (actor && !getUserData(actor.rig.root)['hitDisabled'] && itemView.state === 'highlighted') {
        guidedTarget = { kind: 'actor', id };
        guidedPos = actor.rig.root.position.clone();
      }
      continue;
    }
    const resolved = resolveStagePropEntry(builtScene, descriptor, itemView.id, {
      allowInactiveAlias: true,
    });
    const shouldSpawnIndependentDynamic =
      resolved !== null &&
      resolved.isAliasOrLink &&
      seenProps.has(resolved.prop) && !isPorchVessel(resolved.prop.spec.id);

    if (resolved && !shouldSpawnIndependentDynamic) {
      const { prop, isAliasOrLink } = resolved;
      const isHeldInHand = Boolean(hiddenHeldPropIds?.has(prop.spec.id) || hiddenHeldPropIds?.has(itemView.id));
      const isHidden = itemView.state === 'hidden' || isHeldInHand;
      const firstBind = !seenProps.has(prop);
      seenProps.add(prop);

      if (!isAliasOrLink) {
        prop.resolvedTargetId = itemView.id;
        prop.group.visible = !isHidden;
        syncPropHitTargets(prop, itemView.id, isHidden || !prop.spec.interactive, itemView.state);
        const explicitWorld = resolveItemExplicitWorldPosition(
          itemView,
          descriptor,
          (x, z) => builtScene.getFloorY(x, z),
        );
        if (explicitWorld !== null) {
          prop.group.position.set(
            explicitWorld.x - prop.spec.position.x,
            explicitWorld.y - prop.spec.position.y,
            explicitWorld.z - prop.spec.position.z,
          );
        } else if (itemView.position !== null) {
          const worldXZ = layoutPointToWorld(descriptor.floorSpace, itemView.position, 0);
          const chair = prop.spec.id === 'front_drinking_glass'
            ? descriptor.interactionAnchors?.['porch_chair_empty_glass_on_chair']?.contact : undefined;
          const dy = chair && Math.hypot(chair.x - worldXZ.x, chair.z - worldXZ.z) < 0.02
            ? chair.y - prop.spec.position.y : builtScene.getFloorY(worldXZ.x, worldXZ.z) - prop.floorY;
          prop.group.position.set(
            worldXZ.x - prop.spec.position.x,
            dy,
            worldXZ.z - prop.spec.position.z,
          );
        } else {
          prop.group.position.set(0, 0, 0);
        }
        prop.group.updateMatrixWorld(true);
        prop.animal?.syncBaseOrigin();
      } else if (firstBind || itemView.state === 'highlighted' || isHeldInHand) {
        prop.resolvedTargetId = itemView.id;
        prop.group.position.set(0, 0, 0);
        prop.group.visible = isRefillableProp(prop.spec.id) || isPorchVessel(prop.spec.id) ? !isHidden : !isHeldInHand;
        syncPropHitTargets(prop, itemView.id, isHidden, itemView.state);
      }

      if (itemView.state === 'highlighted' && !isHidden) {
        guidedTarget = { kind: 'item', id: itemView.id };
        const animalOffset = prop.animal?.getLocalOffset() ?? { x: 0, y: 0, z: 0 };
        const front = builtScene.frontGeometry;
        const anchor = prop.spec.id === 'front_window'
          ? (front && getUserData(prop.hitProxy)['windowOpen'] === true
            ? { x: front.winX + front.shutterW + 0.1, y: front.winCenterY, z: front.facadeZ + 0.45 }
            : prop.spec.position)
          : prop.beaconPos;
        guidedPos = {
          x: anchor.x + prop.group.position.x + animalOffset.x,
          y: anchor.y + prop.group.position.y + animalOffset.y,
          z: anchor.z + prop.group.position.z + animalOffset.z,
        };
        guidedFloorY = (prop.animal?.getCurrentFloorY() ?? prop.floorY) + 0.03;
      }
      continue;
    }

    const worldPos = resolveItemWorldPosition(
      itemView,
      descriptor,
      (x, z) => builtScene.getFloorY(x, z),
    );
    if (worldPos === null) continue;
    seenDynamic.add(itemView.id);
    const floorY = builtScene.getFloorY(worldPos.x, worldPos.z);
    const [dynW, dynH, dynD] = resolveDynamicDimensions(itemView.id);
    const proxyW = Math.min(0.42, Math.max(0.22, dynW + 0.08));
    const proxyH = Math.min(0.48, Math.max(0.26, dynH + 0.06));
    const proxyD = Math.min(0.42, Math.max(0.22, dynD + 0.08));

    let dyn = dynamicItems.get(itemView.id);
    if (!dyn) {
      const reg = new DisposableRegistry();
      const group = new THREE.Group();
      const visual = createProceduralDynamicItemVisual(
        itemView.id,
        descriptor,
        reg,
        shadowsEnabled,
        paletteOverrides,
      );
      group.add(visual);

      const hitProxy = new THREE.Mesh(
        reg.trackGeometry(new THREE.BoxGeometry(proxyW, proxyH, proxyD)),
        reg.trackMaterial(
          new THREE.MeshBasicMaterial({ transparent: true, opacity: 0, depthWrite: false }),
        ),
      );
      hitProxy.position.set(0, proxyH * 0.5, 0);
      hitProxy.visible = true;
      hitProxy.layers.set(HITBOX_LAYER);
      prepareMeshForBvh(hitProxy, { registry: reg });
      getUserData(hitProxy)['stageTarget'] = { kind: 'item', id: itemView.id };
      getUserData(hitProxy)['hitPriority'] = 5;
      getUserData(hitProxy)['isHitProxy'] = true;
      group.add(hitProxy);

      scene.add(group);
      dyn = { id: itemView.id, group, hitProxy, registry: reg, position: worldPos };
      dynamicItems.set(itemView.id, dyn);
    }

    dyn.position = worldPos;
    dyn.group.position.set(worldPos.x, worldPos.y, worldPos.z);
    dyn.group.updateMatrixWorld(true);
    const isHidden = itemView.state === 'hidden' || Boolean(hiddenHeldPropIds?.has(itemView.id));
    dyn.group.visible = !isHidden;
    getUserData(dyn.hitProxy)['hitDisabled'] = isHidden;

    if (itemView.state === 'highlighted' && !isHidden) {
      guidedTarget = { kind: 'item', id: itemView.id };
      guidedPos = { x: worldPos.x, y: worldPos.y + Math.max(0.55, dynH + 0.25), z: worldPos.z };
      guidedFloorY = Math.max(worldPos.y, floorY) + 0.03;
    }
  }

  const windowProp = builtScene.propsById.get('front_window');
  if (windowProp && !seenProps.has(windowProp) && shutterApertureHighlighted(snapshot, descriptor)) {
    const defaultId = windowProp.spec.itemId ?? windowProp.spec.touchAreaId ?? windowProp.spec.id;
    seenProps.add(windowProp);
    windowProp.resolvedTargetId = defaultId;
    windowProp.group.visible = true;
    windowProp.group.position.set(0, 0, 0);
    syncPropHitTargets(windowProp, defaultId, !windowProp.spec.interactive, 'highlighted');
    const front = builtScene.frontGeometry;
    const anchor = front && getUserData(windowProp.hitProxy)['windowOpen'] === true
      ? { x: front.winX + front.shutterW + 0.1, y: front.winCenterY, z: front.facadeZ + 0.45 }
      : windowProp.spec.position;
    guidedTarget = { kind: 'item', id: defaultId };
    guidedPos = { x: anchor.x, y: anchor.y, z: anchor.z };
    guidedFloorY = windowProp.floorY + 0.03;
  }

  for (const prop of builtScene.props) {
    if (!seenProps.has(prop)) {
      const defaultId = prop.spec.itemId ?? prop.spec.touchAreaId ?? prop.spec.id;
      const isHeldInHand = Boolean(hiddenHeldPropIds?.has(defaultId) || hiddenHeldPropIds?.has(prop.spec.id));
      prop.group.visible = !isHeldInHand;
      prop.group.position.set(0, 0, 0);
      prop.animal?.syncBaseOrigin();
      prop.resolvedTargetId = defaultId;
      syncPropHitTargets(prop, defaultId, !prop.spec.interactive || isHeldInHand);
    }
  }

  for (const [id, dyn] of dynamicItems) {
    if (!seenDynamic.has(id)) {
      scene.remove(dyn.group);
      dyn.registry.disposeAll();
      dynamicItems.delete(id);
    }
  }

  const pane = builtScene.propsById.get('front_window');
  if (pane) builtScene.setShuttersOpen?.(getUserData(pane.hitProxy)['windowOpen'] === true);
  return { guidedPos, guidedFloorY, guidedTarget };
}

export function reconcileDoorwaysState(
  builtScene: BuiltScene,
  snapshot: TownStageSnapshot,
): void {
  const seenDoorways = new Set<string>();
  // Apertures are the newer seam for the same doors: one laid over a doorway wins.
  for (const dwView of apertureDoorwayViews(snapshot, new Set(builtScene.doorwaysById.keys()))) {
    const built = builtScene.doorwaysById.get(dwView.id);
    if (!built) continue;
    seenDoorways.add(built.spec.id);
    built.open = dwView.open;
    // The opening is a stationary sibling of the hinged panel. Keep the
    // full entrance tappable even when the leaf has swung out of the way.
    if (built.spec.id === 'door_to_living' && built.spec.touchAreaId === 'ta_fh_front_door') {
      getUserData(built.hitProxy)['hitPriority'] = dwView.open ? 5 : 2;
    }
    built.highlighted = dwView.highlighted;
    built.panelPivot.rotation.y =
      !built.isLowProfileThreshold && dwView.open
        ? -Math.PI * (built.spec.touchAreaId === 'ta_fh_front_door' ? 0.5 : 0.42) : 0;
    if (built.highlightMaterial) {
      built.highlightMaterial.emissiveIntensity = dwView.highlighted ? 0.45 : 0;
    }
  }

  for (const built of builtScene.doorways) {
    if (!seenDoorways.has(built.spec.id)) {
      built.open = false;
      getUserData(built.hitProxy)['hitPriority'] = 2;
      built.highlighted = false;
      built.panelPivot.rotation.y = 0;
      if (built.highlightMaterial) {
        built.highlightMaterial.emissiveIntensity = 0;
      }
    }
  }
}

export function inWindowAlcove(scene: BuiltScene, position: StageVec3): boolean {
  const front = scene.frontGeometry;
  return !!front && Math.abs(position.x - front.winX) <= front.winW * 0.5 + 0.06
    && position.z <= front.facadeZ + 0.05;
}

export function syncFamilyHouseAutoShutters(
  builtScene: BuiltScene | null,
  descriptor: StageSceneDescriptor | null,
  actors: ReadonlyMap<string, ActorState>,
  explicitOverride: boolean | null,
  elapsedSec: number,
): void {
  if (!builtScene?.setShuttersOpen || !descriptor || resolveFamilyHouseRoomKey(descriptor.id) !== 'front') return;
  let occupied = false;
  for (const actor of actors.values()) {
    if (actor.kind !== 'npc') continue;
    const inside = inWindowAlcove(builtScene, actor.position);
    occupied ||= inside;
    const revealed = inside && explicitOverride !== false;
    if (revealed && !actor.windowRevealed) actor.waveUntil = elapsedSec + 3.2;
    if (!revealed) delete actor.waveUntil;
    actor.windowRevealed = revealed;
    const disabled = inside && !revealed;
    getUserData(actor.rig.root)['hitDisabled'] = disabled;
    const data = getUserData(actor.hitProxy);
    data['hitDisabled'] = disabled;
    // Only expose the upper body above the sill. Restore the ordinary proxy
    // when the same actor steps out onto the porch.
    if (inside || data['alcove'] === true) {
      data['alcove'] = inside;
      actor.hitProxy.position.y = inside ? 1.37 : 0.78;
      actor.hitProxy.scale.y = inside ? 0.54 : 1;
    }
  }
  builtScene.setShuttersOpen(explicitOverride ?? occupied);
}

export function projectStageTarget(
  target: TownStageTarget,
  camera: THREE.PerspectiveCamera,
  builtScene: BuiltScene,
  descriptor: StageSceneDescriptor,
  actors: ReadonlyMap<string, { readonly kind: 'player' | 'npc'; readonly rig: { readonly root: THREE.Group }; readonly hitProxy: THREE.Mesh }>,
  dynamicItems: ReadonlyMap<string, DynamicItemEntry>,
  width: number,
  height: number,
  overview = false,
): StageScreenProjection | null {
  let obj: THREE.Object3D | null;
  if (target.kind === 'actor') {
    const actor = actors.get(target.id);
    if (!actor) {
      obj = null;
    } else if (overview && getUserData(actor.hitProxy)['alcove'] === true) {
      // Overview labels use canonical standing centers, independent of the
      // sill and other foreground occluders. Follow projects the visible target.
      const { x, z } = actor.rig.root.position;
      obj = new THREE.Object3D();
      obj.position.set(x, builtScene.getFloorY(x, z) + 0.78, z);
    } else if (actor.kind === 'player') {
      const worldPos = new THREE.Vector3();
      actor.hitProxy.getWorldPosition(worldPos);
      const box = new THREE.Box3().setFromObject(actor.hitProxy);
      const canonicalCenterY = actor.rig.root.position.y + 0.78;
      if (!box.isEmpty() && canonicalCenterY >= box.min.y && canonicalCenterY <= box.max.y) {
        const marker = new THREE.Object3D();
        marker.position.set(worldPos.x, canonicalCenterY, worldPos.z);
        return projectTargetToScreen(marker, camera, width, height);
      }
      obj = actor.hitProxy;
    } else {
      obj = actor.hitProxy;
    }
  } else if (target.kind === 'doorway') {
    const entry = builtScene.doorwaysById.get(target.id);
    obj = entry?.hitProxy ?? null;
    // Project the authored center, independent of the threshold tap margin.
    if (entry?.spec.isFrontThreshold) {
      const b = entry.spec.hitBox;
      obj = new THREE.Object3D();
      obj.position.set((b.minX + b.maxX) / 2, (b.minY + b.maxY) / 2, (b.minZ + b.maxZ) / 2);
    }
  } else if (target.kind === 'item') {
    const prop = resolveStagePropEntry(builtScene, descriptor, target.id)?.prop;
    obj = dynamicItems.get(target.id)?.hitProxy ?? prop?.hitProxy ?? null;
    if (!overview && prop?.spec.id === 'front_window' && getUserData(prop.hitProxy)['windowOpen'] === true) {
      obj = builtScene.shutterProxies?.[1] ?? obj;
    }
  } else {
    const worldXZ = layoutPointToWorld(descriptor.floorSpace, target.point, 0);
    const y = builtScene.getFloorY(worldXZ.x, worldXZ.z);
    const marker = new THREE.Object3D();
    marker.position.set(worldXZ.x, y, worldXZ.z);
    return projectTargetToScreen(marker, camera, width, height);
  }
  return obj ? projectTargetToScreen(obj, camera, width, height) : null;
}

export function syncStageFadeVisuals(
  renderer: ThreeTownStageRendererAdapter,
  baseExposure: number,
  fadeOpacity: number,
  reducedMotion: boolean,
): void {
  const fade = reducedMotion ? 1 : fadeOpacity;
  const clamped = Math.max(0.55, Math.min(1, fade));
  const isOpaque = reducedMotion || clamped >= 0.999;
  renderer.domElement.style.opacity = isOpaque ? '1' : clamped.toFixed(3);
  renderer.toneMappingExposure = isOpaque
    ? baseExposure
    : baseExposure * (0.45 + 0.55 * clamped);
}

export function createStageBudgetStats(params: {
  readonly renderer: ThreeTownStageRendererAdapter | null;
  readonly currentFps: number;
  readonly pixelRatio: number;
  readonly roomSwitches: number;
  readonly contextLostCount: number;
  readonly currentSceneId: string;
  readonly activeConcurrentGlbs: number;
  readonly peakConcurrentGlbs: number;
  readonly quality: TownStageQuality;
}): StageBudgetStats {
  const info = params.renderer?.info;
  return {
    fps: params.currentFps,
    draws: info?.render.calls ?? 0,
    triangles: info?.render.triangles ?? 0,
    geometries: info?.memory.geometries ?? 0,
    textures: info?.memory.textures ?? 0,
    pixelRatio: params.pixelRatio,
    roomSwitches: params.roomSwitches,
    contextLostCount: params.contextLostCount,
    currentSceneId: params.currentSceneId,
    activeConcurrentGlbs: params.activeConcurrentGlbs,
    peakConcurrentGlbs: params.peakConcurrentGlbs,
    shadowMapEnabled: params.renderer?.shadowMap.enabled ?? false,
    floatPmremEnabled: params.quality.floatEnvironmentMaps,
  };
}
