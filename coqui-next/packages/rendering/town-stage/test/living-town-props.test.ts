// @vitest-environment jsdom
import { describe, expect, it } from 'vitest';
import * as THREE from 'three';
import { getTownScene } from '../src/index.ts';
import { DEFAULT_APPEARANCE } from './helpers.ts';
import { makeLivingHarness, type LivingHarness } from './living-town-harness.ts';

function isMesh(o: THREE.Object3D): o is THREE.Mesh {
  return o instanceof THREE.Mesh;
}
function isInstanced(o: THREE.Object3D): o is THREE.InstancedMesh {
  return o instanceof THREE.InstancedMesh;
}

async function roomHarness(roomId: string, reducedMotion = false): Promise<LivingHarness> {
  const room = getTownScene(roomId);
  if (!room) throw new Error(`no room ${roomId}`);
  return makeLivingHarness({
    snapshot: {
      sceneId: roomId,
      roomId,
      buildingId: room.buildingId,
      reducedMotion,
      actors: [
        {
          id: 'player',
          kind: 'player',
          position: { x: 108, y: 281 },
          heading: 0,
          animation: 'idle',
          appearance: DEFAULT_APPEARANCE,
        },
      ],
      items: [],
      doorways: [],
    },
    descriptor: (id) => getTownScene(id),
  });
}

function withStates(h: LivingHarness, states: readonly { id: string; state: string }[], reducedMotion = false): void {
  h.stage.apply({ ...h.internals.snapshot, propStates: states, reducedMotion });
}

function propMaterials(h: LivingHarness, id: string): THREE.Material[] {
  const prop = h.internals.builtScene?.propsById.get(id);
  if (!prop) throw new Error(`no prop ${id}`);
  const out: THREE.Material[] = [];
  prop.group.traverse((o) => {
    if (isMesh(o)) {
      const m: THREE.Material | THREE.Material[] = o.material;
      out.push(...(Array.isArray(m) ? m : [m]));
    }
  });
  return out;
}

describe('PropStateVisuals (LT06)', () => {
  it('a lamp that is on gets one glow disc and an emissive clone; off restores the original materials', async () => {
    const h = await roomHarness('family_house_living');
    h.step(16, 3);
    const before = propMaterials(h, 'living_lamp_prop');
    expect(before.length).toBeGreaterThan(0);
    withStates(h, [{ id: 'living_lamp_prop', state: 'on' }]);
    h.step(16, 3);
    const debug = h.internals.living.propVisualsDebug();
    expect(debug?.activeIds).toEqual(['living_lamp_prop']);
    expect(debug?.visualKinds).toEqual({ living_lamp_prop: 'lamp' });
    expect(debug?.glowDiscs).toBe(1);
    expect(debug?.extraDrawCalls).toBe(1);
    const lit = propMaterials(h, 'living_lamp_prop');
    expect(lit.some((m) => !before.includes(m))).toBe(true);
    expect(lit.some((m) => m instanceof THREE.MeshStandardMaterial && m.emissiveIntensity === 0.3)).toBe(true);
    withStates(h, [{ id: 'living_lamp_prop', state: 'off' }]);
    h.step(16, 2);
    expect(propMaterials(h, 'living_lamp_prop')).toEqual(before);
    expect(h.internals.living.propVisualsDebug()?.glowDiscs).toBe(0);
    h.stage.dispose();
  });

  it('a radio that is playing is one InstancedMesh of 3 notes, and holds still under reduced motion', async () => {
    const h = await roomHarness('family_house_living');
    h.step(16, 3);
    withStates(h, [{ id: 'decor_living_radio', state: 'playing' }]);
    h.step(16, 3);
    const debug = h.internals.living.propVisualsDebug();
    expect(debug?.visualKinds).toEqual({ decor_living_radio: 'radio' });
    expect(debug?.noteMeshes).toBe(1);
    expect(debug?.extraDrawCalls).toBe(1);
    const notes: THREE.InstancedMesh[] = [];
    h.internals.builtScene?.group.traverse((o) => { if (isInstanced(o) && o.parent?.name === 'prop_state_visuals') notes.push(o); });
    expect(notes).toHaveLength(1);
    expect(notes[0]?.count).toBe(3);
    const m0 = new THREE.Matrix4();
    const m1 = new THREE.Matrix4();
    notes[0]?.getMatrixAt(0, m0);
    h.step(100, 5);
    notes[0]?.getMatrixAt(0, m1);
    expect(m0.equals(m1)).toBe(false);
    h.stage.dispose();

    const r = await roomHarness('family_house_living', true);
    withStates(r, [{ id: 'decor_living_radio', state: 'playing' }], true);
    const rn: THREE.InstancedMesh[] = [];
    r.internals.builtScene?.group.traverse((o) => { if (isInstanced(o) && o.parent?.name === 'prop_state_visuals') rn.push(o); });
    const a = new THREE.Matrix4();
    const b = new THREE.Matrix4();
    rn[0]?.getMatrixAt(1, a);
    r.stage.stepFrameForTest(5000);
    r.stage.stepFrameForTest(9000);
    rn[0]?.getMatrixAt(1, b);
    expect(a.equals(b)).toBe(true);
    r.stage.dispose();
  });

  it('a watered plant tints a clone and leaves the shared preset material untouched', async () => {
    const h = await roomHarness('family_house_living');
    h.step(16, 3);
    const before = propMaterials(h, 'decor_living_plant');
    const hexes = (list: readonly THREE.Material[]): number[] =>
      list.map((m) => (m instanceof THREE.MeshStandardMaterial ? m.color.getHex() : -1));
    const snapshots = hexes(before);
    withStates(h, [{ id: 'decor_living_plant', state: 'watered' }]);
    h.step(16, 2);
    expect(h.internals.living.propVisualsDebug()?.visualKinds).toEqual({ decor_living_plant: 'plant' });
    expect(hexes(before)).toEqual(snapshots);
    const now = propMaterials(h, 'decor_living_plant');
    expect(now.some((m) => !before.includes(m))).toBe(true);
    const lifted = now.filter((m) => m instanceof THREE.MeshStandardMaterial && !before.includes(m));
    expect(lifted.length).toBeGreaterThan(0);
    for (const m of lifted) {
      if (!(m instanceof THREE.MeshStandardMaterial)) continue;
      expect(m.emissive.getHex()).not.toBe(0);
      expect(m.emissiveIntensity).toBe(0.12);
    }
    const roughness = (list: readonly THREE.Material[]): number =>
      list.reduce((sum, m) => sum + (m instanceof THREE.MeshStandardMaterial ? m.roughness : 0), 0);
    expect(roughness(now)).toBeLessThan(roughness(before));
    // A fresher tint never darkens a material: lightness does not drop.
    const lightness = (list: readonly THREE.Material[]): number =>
      list.reduce((sum, m) => {
        const out = { h: 0, s: 0, l: 0 };
        if (m instanceof THREE.MeshStandardMaterial) m.color.getHSL(out);
        return sum + out.l;
      }, 0);
    expect(lightness(now)).toBeGreaterThanOrEqual(lightness(before));
    h.stage.dispose();
  });

  it('draws an unknown id, an unknown state, or a prop with no look as its default, and clears with an empty list', async () => {
    const h = await roomHarness('family_house_living');
    h.step(16, 3);
    withStates(h, [
      { id: 'no_such_prop', state: 'on' },
      { id: 'living_lamp_prop', state: 'glowing' },
      { id: 'decor_living_radio', state: 'on' },
    ]);
    h.step(16, 2);
    expect(h.internals.living.propVisualsDebug()?.activeIds).toEqual([]);
    withStates(h, [{ id: 'living_lamp_prop', state: 'on' }, { id: 'decor_living_radio', state: 'playing' }]);
    h.step(16, 2);
    expect(h.internals.living.propVisualsDebug()?.activeIds).toEqual(['decor_living_radio', 'living_lamp_prop']);
    withStates(h, []);
    h.step(16, 2);
    const cleared = h.internals.living.propVisualsDebug();
    expect(cleared?.activeIds).toEqual([]);
    expect(cleared?.liveResources).toBe(0);
    h.stage.dispose();
  });

  it('stays within 60 draw calls in the plaza with every look on', async () => {
    const h = await roomHarness('plaza_square');
    h.step(16, 3);
    const room = getTownScene('plaza_square');
    const lampOverlay = room?.dynamicOverlays.find((o) => o.kind === 'light');
    withStates(h, [
      { id: 'decor_plaza_lamp', state: 'on' },
      ...(lampOverlay ? [{ id: lampOverlay.id, state: 'on' }] : []),
      { id: 'ta_plaza_music', state: 'playing' },
      { id: 'ta_plaza_flower', state: 'watered' },
    ]);
    h.step(16, 5);
    expect(h.mock.stats.lastDrawCalls).toBeLessThanOrEqual(60);
    expect((h.internals.living.propVisualsDebug()?.activeIds.length ?? 0)).toBeGreaterThan(0);
    h.stage.dispose();
  });

  it('disposes every allocated look on a room switch and on dispose()', async () => {
    const h = await roomHarness('family_house_living');
    h.step(16, 3);
    withStates(h, [{ id: 'living_lamp_prop', state: 'on' }, { id: 'decor_living_radio', state: 'playing' }, { id: 'decor_living_plant', state: 'watered' }]);
    h.step(16, 3);
    const live = h.internals.living;
    expect(live.propVisualsDebug()?.activeIds).toHaveLength(3);
    const geoms = new Set<THREE.BufferGeometry>();
    h.internals.builtScene?.group.traverse((o) => {
      if (o.parent?.name === 'prop_state_visuals' && isMesh(o)) geoms.add(o.geometry);
    });
    expect(geoms.size).toBeGreaterThan(0);
    let disposed = 0;
    for (const g of geoms) g.addEventListener('dispose', () => { disposed += 1; });
    h.stage.apply({ ...h.internals.snapshot, sceneId: 'plaza_square', roomId: 'plaza_square', buildingId: 'town', propStates: [] });
    await new Promise((r) => setTimeout(r, 50));
    h.step(16, 5);
    expect(disposed).toBe(geoms.size);
    expect(live.propVisualsDebug()?.activeIds).toEqual([]);
    h.stage.dispose();
    expect(live.propVisualsDebug()).toBeNull();
  });
});
