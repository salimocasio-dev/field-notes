// @vitest-environment jsdom
import type { TownStageSnapshot } from '@coqui/contracts';
import * as THREE from 'three';
import { afterEach, describe, expect, it } from 'vitest';
import {
  buildFamilyHouseFrontScene,
  buildFamilyHouseKitchenScene,
  buildRiggedCharacter,
  buildSceneFromDescriptor,
  DisposableRegistry,
  GlbAssetLoader,
  resolveHairColor,
  type StageSceneDescriptor,
  updateCharacterAnimation,
  updateNpcHeadLook,
} from '../src/index.ts';
import { actorRigSignature, resolveActorModelSpec } from '../src/character-look.ts';
import {
  DRESSED_PRESET_BODY_IDS,
  FAMILY_HOUSE_CAST,
  isDressedPresetBody,
  normalizeGearIds,
} from '../src/character-models.ts';
import { isMesh } from '../src/types.ts';
import { collectSceneAssetIds, reconcileActorsState, type ActorState } from '../src/stage-helpers.ts';
import { DEFAULT_APPEARANCE, makeTestSceneDescriptor, makeTestSnapshot } from './helpers.ts';
import {
  makeDomeHairGltf, makeDressedRigGltf, makeFaceRigGltf, makeHairGltf, makePonytailHairGltf, makeRigWithAuthoredParts,
} from './rig-fixtures.ts';

type ActorView = TownStageSnapshot['actors'][number];

const npc = (id: string, appearance: ActorView['appearance'] = null): ActorView => ({
  id, kind: 'npc', position: { x: 100, y: 240 }, heading: 0, animation: 'idle', appearance,
});
const player = (gearIds: string[]): ActorView => ({
  id: 'player', kind: 'player', position: { x: 108, y: 281 }, heading: 0, animation: 'idle',
  appearance: { ...DEFAULT_APPEARANCE, bodyId: 'body_work_shirt', hairId: 'hair_side_part', gearIds },
});
// The content pack still describes both grandparents with blonde hair and a sunhat.
const packGrandpa = (): ActorView => npc('abuelo', {
  ...DEFAULT_APPEARANCE, bodyId: 'body_cardigan', hairId: 'hair_side_part',
  hairColorId: 'hair_blonde', gearIds: ['acc_sunhat', 'acc_mustache'],
});

const room = makeTestSceneDescriptor('cast_room');

describe('cast looks resolve by stable cast ID', () => {
  it('mirrors the workshop family presets', () => {
    const gear = (id: string) => [...(FAMILY_HOUSE_CAST[id]?.gearIds ?? [])];
    expect(gear('abuela')).toEqual(['acc_glasses_round']);
    expect(gear('abuelo')).toEqual(['acc_mustache']);
    expect(gear('papa')).toEqual(['acc_mustache']);
    expect(gear('hermana')).toEqual(['acc_backpack']);
    expect(gear('mama')).toEqual([]);
    expect(FAMILY_HOUSE_CAST['abuelo']?.hairColorId).toBe('hair_gray');
    expect(FAMILY_HOUSE_CAST['abuela']?.hairColorId).toBe('hair_silver');
  });

  it('keeps Abuela silver with round glasses in every room, and her apron in the kitchen', () => {
    for (const descriptor of [buildFamilyHouseFrontScene(), buildFamilyHouseKitchenScene(), room]) {
      const spec = resolveActorModelSpec(npc('abuela'), descriptor);
      expect(spec.hairModelId, descriptor.id).toBe('hair_bun');
      expect(spec.hairColorId, descriptor.id).toBe('hair_silver');
      expect(spec.gearIds, descriptor.id).toEqual(['acc_glasses_round']);
    }
    expect(resolveActorModelSpec(npc('abuela'), buildFamilyHouseKitchenScene()).bodyModelId).toBe('body_apron_walking');
    expect(resolveActorModelSpec(npc('abuela'), buildFamilyHouseFrontScene()).bodyModelId).toBe('body_cardigan_walking');
    expect(resolveActorModelSpec(npc('abuela'), room).bodyModelId).toBe('body_cardigan_walking');
  });

  it('gives Abuelo gray hair and only his mustache outside the Family House', () => {
    const spec = resolveActorModelSpec(packGrandpa(), room);
    expect(spec).toMatchObject({
      bodyModelId: 'body_cardigan_walking', hairModelId: 'hair_side_part',
      hairColorId: 'hair_gray', gearIds: ['acc_mustache'],
    });
  });

  it('gives Papi a mustache, Sofía a backpack and Mami nothing', () => {
    expect(resolveActorModelSpec(npc('papa'), room).gearIds).toEqual(['acc_mustache']);
    expect(resolveActorModelSpec(npc('hermana'), room).gearIds).toEqual(['acc_backpack']);
    expect(resolveActorModelSpec(npc('mama'), room).gearIds).toEqual([]);
  });

  it("keeps a player's own saved gear, normalized", () => {
    const spec = resolveActorModelSpec(
      player(['acc_cap', 'acc_glasses_rect', 'acc_glasses', 'acc_sunhat', ' acc_backpack ']), room);
    expect(spec.gearIds).toEqual(['acc_backpack', 'acc_cap', 'acc_glasses_rect']);
    expect(spec.hairModelId).toBe('hair_side_part');
  });

  it('never gives a dressed preset body a separate hair model', () => {
    expect([...DRESSED_PRESET_BODY_IDS].sort()).toEqual(
      ['house_abuela', 'house_abuelo', 'house_mami', 'house_papi', 'house_sofia']);
    expect(isDressedPresetBody('house_papi')).toBe(true);
    expect(isDressedPresetBody('body_work_shirt_walking')).toBe(false);
    const dressed: StageSceneDescriptor = { ...room, npcs: [{
      id: 'abuela', npcId: 'abuela', bodyModelId: 'house_abuela', hairModelId: 'hair_bun',
      hairTokenId: 'hair_silver', position: { x: 0, y: 0, z: 0 }, rotationY: 0,
      walkTo: { x: 0, y: 0, z: 0 }, spotId: 'abuela_spot', interactive: true,
    }] };
    const spec = resolveActorModelSpec(npc('abuela'), dressed);
    expect(spec.bodyModelId).toBe('house_abuela');
    expect(spec.hairModelId).toBeNull();
    expect(spec.gearIds).toEqual(['acc_glasses_round']);
  });
});

describe('gear ids and rig signatures', () => {
  it('normalizes gear: trimmed, known, one per kind, sorted, input untouched', () => {
    const input = [' acc_glasses_round ', 'acc_glasses_rect', '', 'acc_unknown', 'acc_cap', 'acc_cap', 'acc_mustache'];
    const copy = [...input];
    expect(normalizeGearIds(input)).toEqual(['acc_cap', 'acc_glasses_round', 'acc_mustache']);
    expect(input).toEqual(copy);
    expect(normalizeGearIds(['acc_backpack', 'acc_cap'])).toEqual(normalizeGearIds(['acc_cap', 'acc_backpack']));
    expect(normalizeGearIds(null)).toEqual([]);
    expect(normalizeGearIds(undefined)).toEqual([]);
  });

  const signature = (view: ActorView, glb = true): string =>
    actorRigSignature(view, resolveActorModelSpec(view, room), glb, glb);

  it('ignores gear order and duplicates, but not a different gear set or eyewear id', () => {
    const base = signature(player(['acc_glasses', 'acc_cap']));
    expect(signature(player(['acc_cap', 'acc_glasses', 'acc_cap']))).toBe(base);
    expect(signature(player(['acc_glasses', 'acc_cap', 'acc_backpack']))).not.toBe(base);
    expect(signature(player(['acc_glasses_round']))).not.toBe(signature(player(['acc_glasses_rect'])));
    expect(base.startsWith('glb:body_work_shirt_walking:hair_side_part:')).toBe(true);
  });

  it('puts cast gear in the signature of NPCs without an appearance', () => {
    expect(signature(npc('abuela'))).toContain(':acc_glasses_round:');
    expect(signature(npc('abuelo'))).toContain('hair_gray:acc_mustache:');
    expect(signature(npc('mama'))).not.toContain('acc_');
    expect(signature(npc('abuela'), false)).toMatch(/^fallback:.*acc_glasses_round$/);
    expect(signature(npc('abuela'), false)).not.toBe(signature(npc('mama'), false));
  });
});

interface Stage {
  readonly actors: Map<string, ActorState>;
  readonly loader: GlbAssetLoader;
  readonly preload: (views: ActorView[], descriptor?: StageSceneDescriptor) => Promise<void>;
  readonly update: (views: ActorView[], descriptor?: StageSceneDescriptor) => void;
}

const disposers: Array<() => void> = [];
afterEach(() => {
  for (const dispose of disposers.splice(0).reverse()) dispose();
});

function makeStage(rigFor: (id: string) => ReturnType<typeof makeFaceRigGltf> = () => makeFaceRigGltf()): Stage {
  const loader = new GlbAssetLoader({
    assets: (id) => id,
    loadGltf: (id) => Promise.resolve(id.startsWith('hair_') ? makeHairGltf() : rigFor(id)),
  });
  const scene = new THREE.Scene();
  const actors = new Map<string, ActorState>();
  const registries: DisposableRegistry[] = [];
  disposers.push(() => {
    for (const actor of actors.values()) actor.registry.disposeAll();
    for (const registry of registries) registry.disposeAll();
    loader.dispose();
  });
  const snapshot = (views: ActorView[]) => makeTestSnapshot({ actors: views });
  return {
    actors, loader,
    preload: async (views, descriptor = room) => {
      await loader.preload(collectSceneAssetIds(descriptor, snapshot(views)));
    },
    update: (views, descriptor = room) => {
      const registry = new DisposableRegistry();
      registries.push(registry);
      const built = buildSceneFromDescriptor(descriptor, () => null, registry);
      reconcileActorsState(scene, built, descriptor, snapshot(views), actors, loader, 0, true, () => undefined);
    },
  };
}

const named = (root: THREE.Object3D, name: string): THREE.Mesh[] => {
  const found: THREE.Mesh[] = [];
  root.traverse((obj) => { if (obj.name === name && isMesh(obj)) found.push(obj); });
  return found;
};
const hairGroups = (root: THREE.Object3D): THREE.Object3D[] => {
  const found: THREE.Object3D[] = [];
  root.traverse((obj) => { if (obj.name.startsWith('hair_')) found.push(obj); });
  return found;
};
const worldBox = (rig: { root: THREE.Object3D }, mesh: THREE.Mesh): THREE.Box3 => {
  rig.root.updateMatrixWorld(true);
  return new THREE.Box3().setFromObject(mesh);
};
/** Bounds in the actor's own frame (x right, y up, z forward), whatever its heading. */
const actorBox = (rig: { root: THREE.Object3D }, mesh: THREE.Mesh): THREE.Box3 => {
  rig.root.updateMatrixWorld(true);
  mesh.geometry.computeBoundingBox();
  const toActor = rig.root.matrixWorld.clone().invert().multiply(mesh.matrixWorld);
  return (mesh.geometry.boundingBox as THREE.Box3).clone().applyMatrix4(toActor);
};
const vertexColor = (mesh: THREE.Mesh): THREE.Color => {
  const color = mesh.geometry.getAttribute('color');
  return new THREE.Color(color.getX(0), color.getY(0), color.getZ(0));
};

describe('cast gear renders on NPCs without an appearance', () => {
  it('fits glasses, mustaches and the backpack to the right bones', async () => {
    const stage = makeStage();
    const views = ['abuela', 'abuelo', 'papa', 'hermana', 'mama'].map((id) => npc(id));
    await stage.preload(views);
    stage.update(views);
    const rig = (id: string) => {
      const actor = stage.actors.get(id);
      if (!actor) throw new Error(id);
      expect(actor.rig.isFallback, id).toBe(false);
      return actor.rig;
    };

    const abuela = rig('abuela');
    const glasses = named(abuela.root, 'gear:acc_glasses');
    expect(glasses).toHaveLength(1);
    expect(glasses[0]?.parent).toBe(abuela.headBone);
    expect(hairGroups(abuela.root)).toHaveLength(1);
    expect(named(abuela.root, 'gear:acc_mustache')).toHaveLength(0);

    const mustaches: Record<string, THREE.Mesh> = {};
    for (const [id, hairColor] of [['abuelo', 'hair_gray'], ['papa', 'hair_black']] as const) {
      const found = named(rig(id).root, 'gear:acc_mustache');
      expect(found, id).toHaveLength(1);
      const mustache = found[0];
      if (!mustache) throw new Error(id);
      expect(mustache.parent).toBe(rig(id).headBone);
      expect(mustache.userData['hitDisabled']).toBe(true);
      const expected = resolveHairColor(hairColor);
      const actual = vertexColor(mustache);
      expect(actual.r).toBeCloseTo(expected.r, 5);
      expect(actual.g).toBeCloseTo(expected.g, 5);
      expect(actual.b).toBeCloseTo(expected.b, 5);
      expect(named(rig(id).root, 'gear:acc_glasses')).toHaveLength(0);
      expect(hairGroups(rig(id).root)).toHaveLength(1);
      mustaches[id] = mustache;
    }
    expect(vertexColor(mustaches['abuelo'] as THREE.Mesh).getHex())
      .not.toBe(vertexColor(mustaches['papa'] as THREE.Mesh).getHex());

    const sofia = rig('hermana');
    const pack = named(sofia.root, 'gear:acc_backpack');
    expect(pack).toHaveLength(1);
    expect(pack[0]?.parent).toBe(sofia.spineBone);
    expect(named(rig('mama').root, 'gear:acc_glasses')).toHaveLength(0);
    expect(named(rig('mama').root, 'gear:acc_mustache')).toHaveLength(0);
    expect(named(rig('mama').root, 'gear:acc_backpack')).toHaveLength(0);

    // Same cardigan body: the lenses sit above the mustache and both stand in
    // front of the 0.24 m deep skull (front surface at z = 0.12).
    const lens = actorBox(abuela, glasses[0] as THREE.Mesh);
    const lip = actorBox(rig('abuelo'), mustaches['abuelo'] as THREE.Mesh);
    const lensY = (lens.min.y + lens.max.y) / 2;
    expect(lensY).toBeGreaterThan(lip.max.y);
    expect((lip.min.y + lip.max.y) / 2).toBeLessThan(lensY);
    expect(lip.max.z).toBeGreaterThan(0.12);
    expect(lens.max.z).toBeGreaterThan(0.12);
    expect(lip.max.z).toBeLessThan(0.12 + 0.05);
    expect(lens.max.z).toBeLessThan(0.12 + 0.05);
  });

  it('keeps authored hair and gear on dressed preset bodies and adds no second copy', async () => {
    const dressed: StageSceneDescriptor = { ...room, npcs: [{
      id: 'abuela', npcId: 'abuela', bodyModelId: 'house_abuela', hairModelId: 'hair_bun',
      hairTokenId: 'hair_silver', position: { x: 0, y: 0, z: 0 }, rotationY: 0,
      walkTo: { x: 0, y: 0, z: 0 }, spotId: 'abuela_spot', interactive: true,
    }, {
      id: 'mama', npcId: 'mama', bodyModelId: 'body_casual_skirt_walking', hairModelId: 'hair_wavy_mid',
      hairTokenId: 'hair_espresso', position: { x: 1, y: 0, z: 0 }, rotationY: 0,
      walkTo: { x: 1, y: 0, z: 0 }, spotId: 'mama_spot', interactive: true,
    }] };
    const stage = makeStage((id) => id === 'house_abuela' ? makeDressedRigGltf() : makeFaceRigGltf());
    const views = [npc('abuela'), npc('mama')];
    const ids = collectSceneAssetIds(dressed, makeTestSnapshot({ actors: views }));
    expect(ids).toContain('house_abuela');
    expect(ids).not.toContain('hair_bun');
    expect(ids).toContain('hair_wavy_mid');
    await stage.preload(views, dressed);
    stage.update(views, dressed);
    const abuela = stage.actors.get('abuela')?.rig;
    if (!abuela) throw new Error('No Abuela');
    expect(abuela.isFallback).toBe(false);
    expect(hairGroups(abuela.root).map((h) => h.name)).toEqual(['hair_bun']);
    expect(named(abuela.root, 'gear:acc_glasses')).toHaveLength(0);
    expect(named(abuela.root, 'acc_glasses_round')).toHaveLength(1);
    expect(hairGroups((stage.actors.get('mama') as ActorState).rig.root).map((h) => h.name)).toEqual(['hair_hair_wavy_mid']);
  });

  it('still adds a requested cap to a dressed body, sized from the bare skull', () => {
    const registry = new DisposableRegistry();
    disposers.push(() => { registry.disposeAll(); });
    const rig = buildRiggedCharacter(makeDressedRigGltf(), makeHairGltf(), 'hair_bun', null, registry,
      false, null, 'house_abuela', ['acc_glasses_round', 'acc_cap', 'acc_mustache']);
    expect(named(rig.root, 'gear:acc_glasses')).toHaveLength(0);
    expect(hairGroups(rig.root).map((h) => h.name)).toEqual(['hair_bun']);
    const cap = named(rig.root, 'gear:acc_cap');
    expect(cap).toHaveLength(1);
    expect(named(rig.root, 'gear:acc_mustache')).toHaveLength(1);
    // The authored bun reaches y = 1.1 + 0.7; the cap must follow the 0.26 m skull instead.
    expect(worldBox(rig, cap[0] as THREE.Mesh).max.y).toBeLessThan(1.1 + 0.5);
  });
});

describe('combined gear follows its bone and stays per actor', () => {
  it('moves with the head and the walk cycle without drifting in bone space', async () => {
    const stage = makeStage();
    const neighbor = npc('neighbor', {
      ...DEFAULT_APPEARANCE, bodyId: 'body_work_shirt', hairId: 'hair_side_part',
      gearIds: ['acc_mustache', 'acc_glasses_rect'],
    });
    const views = [player(['acc_glasses_round', 'acc_cap', 'acc_backpack']), neighbor];
    await stage.preload(views);
    stage.update(views);
    const gearOf = (id: string) => {
      const rig = stage.actors.get(id)?.rig;
      if (!rig) throw new Error(id);
      const meshes: THREE.Mesh[] = [];
      rig.root.traverse((obj) => {
        if (isMesh(obj) && obj.name.startsWith('gear:')) meshes.push(obj);
      });
      return { rig, meshes };
    };
    const a = gearOf('player');
    const b = gearOf('neighbor');
    expect(a.meshes.map((m) => m.name).sort()).toEqual(['gear:acc_backpack', 'gear:acc_cap', 'gear:acc_glasses']);
    expect(b.meshes.map((m) => m.name).sort()).toEqual(['gear:acc_glasses', 'gear:acc_mustache']);

    const before = new Map(a.meshes.concat(b.meshes).map((m) => [m, m.matrix.clone()]));
    const glassesBefore = worldBox(a.rig, a.meshes.find((m) => m.name === 'gear:acc_glasses') as THREE.Mesh).getCenter(new THREE.Vector3());
    for (let i = 0; i < 40; i += 1) {
      for (const { rig } of [a, b]) {
        updateNpcHeadLook(rig, rig.root.getWorldPosition(new THREE.Vector3()).add(new THREE.Vector3(1.5, 0, 0.5)), 0.1, false);
        updateCharacterAnimation(rig, 0.05, 0.05 * i, 'walk', 0, false);
      }
    }
    for (const { rig, meshes } of [a, b]) {
      rig.root.updateMatrixWorld(true);
      expect(rig.headLookYaw).not.toBe(0);
      for (const mesh of meshes) {
        expect(mesh.matrix.equals(before.get(mesh) as THREE.Matrix4), mesh.name).toBe(true);
        const bone = mesh.parent;
        expect(bone instanceof THREE.Bone, mesh.name).toBe(true);
        const expected = mesh.position.clone().applyMatrix4(bone?.matrixWorld ?? new THREE.Matrix4());
        expect(mesh.getWorldPosition(new THREE.Vector3()).distanceTo(expected), mesh.name).toBeLessThan(1e-6);
      }
    }
    const glassesAfter = worldBox(a.rig, a.meshes.find((m) => m.name === 'gear:acc_glasses') as THREE.Mesh).getCenter(new THREE.Vector3());
    expect(glassesAfter.distanceTo(glassesBefore)).toBeGreaterThan(1e-3);

    // Nothing is shared between actors, so one actor's rebuild cannot touch the other's gear.
    const shared = new Set<unknown>();
    for (const mesh of a.meshes) { shared.add(mesh.geometry); shared.add(mesh.material); }
    for (const mesh of b.meshes) {
      expect(shared.has(mesh.geometry)).toBe(false);
      expect(shared.has(mesh.material)).toBe(false);
    }
    let disposedByOther = 0;
    for (const mesh of b.meshes) {
      mesh.geometry.addEventListener('dispose', () => { disposedByOther += 1; });
      (mesh.material as THREE.Material).addEventListener('dispose', () => { disposedByOther += 1; });
    }
    stage.update([player(['acc_cap']), neighbor]);
    expect(stage.actors.get('neighbor')?.rig).toBe(b.rig);
    expect(disposedByOther).toBe(0);
    expect(b.meshes.every((m) => m.geometry.getAttribute('position').count > 0)).toBe(true);
  });
});

describe('fallback, rebuild and release', () => {
  it('starts as a fallback keyed by its gear, rebuilds as GLB and disposes gear once on removal', async () => {
    const stage = makeStage();
    const views = [npc('abuela'), npc('abuelo')];
    stage.update(views);
    const first = stage.actors.get('abuela');
    expect(first?.rig.isFallback).toBe(true);
    expect(first?.rigSignature).toMatch(/^fallback:.*acc_glasses_round$/);
    expect(stage.actors.get('abuelo')?.rigSignature).toMatch(/^fallback:.*acc_mustache$/);

    await stage.preload(views);
    stage.update(views);
    const rebuilt = stage.actors.get('abuela');
    expect(rebuilt?.rig.isFallback).toBe(false);
    expect(rebuilt?.rigSignature).toContain(':acc_glasses_round:');
    const gear = named(rebuilt?.rig.root as THREE.Object3D, 'gear:acc_glasses')[0];
    if (!gear) throw new Error('No glasses');
    const counts = { geometry: 0, material: 0 };
    gear.geometry.addEventListener('dispose', () => { counts.geometry += 1; });
    (gear.material as THREE.Material).addEventListener('dispose', () => { counts.material += 1; });
    const other = stage.actors.get('abuelo')?.rig.root.getObjectByName('gear:acc_mustache');
    expect(other).toBeDefined();

    stage.update([npc('abuelo')]);
    expect(stage.actors.has('abuela')).toBe(false);
    expect(counts).toEqual({ geometry: 1, material: 1 });
    expect(stage.actors.get('abuelo')?.rig.root.getObjectByName('gear:acc_mustache')).toBe(other);
  });
});

describe('capped hair and authored gear kinds', () => {
  const build = (body: ReturnType<typeof makeFaceRigGltf>, hairId: string, gear: string[], dome = false) => {
    const registry = new DisposableRegistry();
    disposers.push(() => { registry.disposeAll(); });
    const hair = dome ? makeDomeHairGltf()
      : hairId === 'hair_ponytail' ? makePonytailHairGltf() : makeHairGltf();
    return buildRiggedCharacter(body, hair, hairId, null, registry, false, null, 'body_child_walking', gear);
  };

  it('keeps a ponytail behind the skull front under a cap', () => {
    const skullFront = 0.12;
    for (const gear of [[], ['acc_cap']]) {
      const rig = build(makeFaceRigGltf(), 'hair_ponytail', gear);
      const group = rig.root.getObjectByName('hair_hair_ponytail');
      if (!group) throw new Error('No hair');
      rig.root.updateMatrixWorld(true);
      const box = new THREE.Box3().setFromObject(group);
      expect(box.max.z, gear.join()).toBeLessThan(skullFront - 0.01);
      // The tail keeps its own depth: it reaches well past the back of the skull.
      expect(box.min.z, gear.join()).toBeLessThan(-skullFront - 0.08);
    }
  });

  /** Vertices of `mesh` in the hair group's frame (metres, Head bone orientation). */
  const inGroupFrame = (group: THREE.Object3D, mesh: THREE.Mesh): THREE.Vector3[] => {
    group.updateWorldMatrix(true, false);
    mesh.updateWorldMatrix(true, false);
    const toGroup = group.matrixWorld.clone().invert().multiply(mesh.matrixWorld);
    const position = mesh.geometry.getAttribute('position');
    return Array.from({ length: position.count },
      (_, i) => new THREE.Vector3().fromBufferAttribute(position, i).applyMatrix4(toGroup));
  };
  const hairVerticesAndBrim = (rig: ReturnType<typeof build>, hairName: string) => {
    const cap = rig.root.getObjectByName('gear:acc_cap');
    const group = rig.root.getObjectByName(hairName);
    if (!cap || !group || !isMesh(cap)) throw new Error('Missing cap or hair');
    rig.root.updateMatrixWorld(true);
    const brim = Math.min(...inGroupFrame(group, cap).map((v) => v.y));
    const vertices: THREE.Vector3[] = [];
    group.traverse((obj) => { if (isMesh(obj)) vertices.push(...inGroupFrame(group, obj)); });
    return { brim, vertices };
  };
  const pitchedHead = (radians: number) => {
    const gltf = makeFaceRigGltf();
    const head = gltf.scene.getObjectByName('Head');
    if (!head) throw new Error('Missing Head bone');
    head.rotation.x = radians;
    return gltf;
  };

  it.each([0, 0.2])('never drops the fringe below the cap brim in front of the face (head pitch %s rad)', (pitch) => {
    const capped = hairVerticesAndBrim(build(pitchedHead(pitch), 'hair_dome', ['acc_cap'], true), 'hair_hair_dome');
    const frontCenter = (v: THREE.Vector3) => v.z > 0 && Math.abs(v.x) < 0.1;
    const samples = capped.vertices.filter(frontCenter);
    expect(samples.length).toBeGreaterThan(20);
    for (const v of samples) expect(v.y).toBeGreaterThanOrEqual(capped.brim + 0.004 - 1e-6);
    // The same predicate would catch hair below the brim without the tuck:
    // a plain dome with no cap reaches well below that height at the front.
    const bare = build(pitchedHead(pitch), 'hair_dome', [], true).root.getObjectByName('hair_hair_dome');
    if (!bare) throw new Error('No hair');
    bare.updateWorldMatrix(true, true);
    const low = [] as THREE.Vector3[];
    bare.traverse((obj) => { if (isMesh(obj)) low.push(...inGroupFrame(bare, obj)); });
    expect(low.filter(frontCenter).some((v) => v.y < capped.brim)).toBe(true);
  });

  it('gives the tucked fringe its own geometry and leaves the shared hair untouched', () => {
    const hair = makeDomeHairGltf();
    const source = (hair.scene.children[0] as THREE.Mesh).geometry;
    source.userData['isSharedGlbAsset'] = true;
    let sourceDisposals = 0;
    source.addEventListener('dispose', () => { sourceDisposals += 1; });
    const buildWith = (gear: string[]) => {
      const registry = new DisposableRegistry();
      const rig = buildRiggedCharacter(makeFaceRigGltf(), hair, 'hair_dome', null, registry, false, null,
        'body_child_walking', gear);
      return { registry, rig };
    };
    const capped = buildWith(['acc_cap']);
    const bare = buildWith([]);
    const fitted = (rig: ReturnType<typeof build>): THREE.BufferGeometry => {
      const group = rig.root.getObjectByName('hair_hair_dome');
      let found: THREE.BufferGeometry | undefined;
      group?.traverse((obj) => { if (isMesh(obj)) found = obj.geometry; });
      if (!found) throw new Error('No hair geometry');
      return found;
    };
    const clone = fitted(capped.rig);
    expect(clone).not.toBe(source);
    expect(fitted(bare.rig)).toBe(source);
    expect(source.userData['isSharedGlbAsset']).toBe(true);
    expect(clone.userData['isSharedGlbAsset']).toBe(false);
    let cloneDisposals = 0;
    clone.addEventListener('dispose', () => { cloneDisposals += 1; });
    bare.registry.disposeAll();
    expect(sourceDisposals).toBe(0);
    expect(cloneDisposals).toBe(0);
    capped.registry.disposeAll();
    expect(sourceDisposals).toBe(0);
    expect(cloneDisposals).toBe(1);
    expect(source.userData['isSharedGlbAsset']).toBe(true);
  });

  it('does not add a cap over an authored sunhat, or glasses over sunglasses', () => {
    const gearNames = (authored: string[], request: string[]) => {
      const rig = build(makeRigWithAuthoredParts(authored), 'hair_side_part', request);
      const found: string[] = [];
      rig.root.traverse((obj) => { if (obj.name.startsWith('gear:')) found.push(obj.name); });
      return found.sort();
    };
    for (const hat of ['acc_sunhat', 'acc_beanie', 'acc_helmet', 'acc_straw_hat']) {
      expect(gearNames([hat], ['acc_cap']), hat).toEqual([]);
    }
    expect(gearNames(['acc_sunglasses'], ['acc_glasses_round'])).toEqual([]);
    expect(gearNames(['acc_beard_short'], ['acc_mustache'])).toEqual([]);
    expect(gearNames(['acc_tote_bag', 'acc_briefcase'], ['acc_cap', 'acc_backpack']))
      .toEqual(['gear:acc_backpack', 'gear:acc_cap']);
    expect(gearNames(['acc_sunhat'], ['acc_glasses_round', 'acc_cap'])).toEqual(['gear:acc_glasses']);
  });
});
