import { TOWN_ACTION_CONTRACT_VERSION, type TownActionRequest } from '@coqui/contracts';
import { buildFamilyHouseLivingScene } from '@coqui/town-scenes';
import { buildSceneFromDescriptor } from '../src/room-builder.ts';
import { reconcileActorsState, type ActorState } from '../src/stage-helpers.ts';
import { applyActionPoseFrame, resolveActionTargetInfo, measureRigDimensions,
  recordLegRestQuats, resolveLegBones } from '../src/town-action-poses.ts';
import * as THREE from 'three';
import { buildRiggedCharacter, DisposableRegistry, GlbAssetLoader, resolveHairColor } from '../src/index.ts';
import { DEFAULT_APPEARANCE, makeTestSnapshot } from './helpers.ts';

const bodies = [
  'body_child', 'body_kid_hoodie', 'body_kid_overalls', 'body_kid_dress',
  'body_apron', 'body_work_shirt', 'body_cardigan', 'body_casual_skirt',
];
const tones = ['skin_light', 'skin_warm', 'skin_tan', 'skin_caramel', 'skin_brown', 'skin_deep'];

export async function inspectWardrobe() {
  const loader = new GlbAssetLoader({ assets: (id) => '/models/' + id + '.glb' });
  const hairId = 'hair_side_part';
  await loader.preload([...bodies.map((id) => id + '_walking'), hairId, 'ani_coqui']);
  const hair = loader.get(hairId);
  const frog = loader.get('ani_coqui');
  if (!hair || !frog) throw new Error('Missing starter pack models');
  const registry = new DisposableRegistry();
  const mascot = buildRiggedCharacter(frog, hair, hairId, null, registry, false,
    { ...DEFAULT_APPEARANCE, bodyId: 'ani_coqui' });
  const frogBox = new THREE.Box3().setFromObject(mascot.root, true);
  registry.disposeAll();
  const renderer = new THREE.WebGLRenderer();
  const w = 240;
  const h = 480;
  renderer.setSize(w, h);
  const scene = new THREE.Scene();

  scene.add(new THREE.AmbientLight(0xffffff, Math.PI));
  const camera = new THREE.OrthographicCamera(-0.5, 0.5, 2, 0, 0.1, 8);
  camera.position.z = 4;
  const gl = renderer.getContext();
  const rows = [];
  for (const bodyId of bodies) {
    const body = loader.get(bodyId + '_walking');
    if (!body) throw new Error(bodyId);
    const kid = bodyId === 'body_child' || bodyId.startsWith('body_kid');
    const draw = (skinToneId: string, accentColorId: string, gearIds: string[] = [], primaryColorId = 'shirt_teal') => {
      const reg = new DisposableRegistry();
      const rig = buildRiggedCharacter(body, hair, hairId, resolveHairColor('hair_black'), reg, false,
        { ...DEFAULT_APPEARANCE, bodyId, hairId, skinToneId, accentColorId, gearIds, primaryColorId });
      scene.add(rig.root);
      renderer.render(scene, camera);
      const pixels = new Uint8Array(w * h * 4);
      gl.readPixels(0, 0, w, h, gl.RGBA, gl.UNSIGNED_BYTE, pixels);
      scene.remove(rig.root);
      reg.disposeAll();
      return pixels;
    };
    const swatches = tones.map((tone) => draw(tone, 'accent_navy'));
    const khaki = draw('skin_light', 'accent_khaki');
    const top = draw('skin_light', 'accent_navy', [], 'shirt_gold');
    const original = draw('', '', [], '');
    const light = swatches[0];
    if (!light) throw new Error(bodyId);
    const lumas = tones.map(() => 0);
    let face = 0;
    let neck = 0;
    let untintedNeck = 0;
    let collar = 0;
    let trousers = 0;
    let pants = 0;
    let bleed = 0;
    let hairPixels = 0;
    let eyes = 0;
    let shoes = 0;
    let shirt = 0;
    const eyeY = kid ? (bodyId === 'body_child' ? 0.94 : 1.02) : 1.51;
    for (let i = 0; i < light.length; i += 4) {
      const y = Math.floor(i / 4 / w) / w;
      const x = Math.abs((i / 4 % w) / w - 0.5);
      const r = light[i] ?? 0;
      const g = light[i + 1] ?? 0;
      const b = light[i + 2] ?? 0;
      if (r + g + b === 0) continue;
      const changed = (pixels: Uint8Array) => pixels[i] !== r || pixels[i + 1] !== g || pixels[i + 2] !== b;
      const skin = swatches.some(changed);
      const bottom = changed(khaki);
      // Use the untinted render to classify facial details, not the
      // candidate shader output (which could already have lost the eyes).
      const source = Math.max(original[i] ?? 0, original[i + 1] ?? 0, original[i + 2] ?? 0);
      const upper = changed(top);
      const shoe = y < 0.065;
      const dark = source > 0 && source < 95;
      const eye = Math.abs(y - eyeY) < 0.075 && x < 0.11 && dark;
      const hairPixel = y > eyeY + 0.08 && dark;
      // Sample the exposed V below the chin and the green fabric on both sides
      // from the original atlas, independently of the shader's skin mask.
      if (bodyId === 'body_kid_hoodie' && y >= 0.81 && y < 0.855 && x < 0.12) {
        const red = original[i] ?? 0;
        const green = original[i + 1] ?? 0;
        if (red > 135 && red > green * 1.25) {
          neck++;
          if (!skin) untintedNeck++;
        }
        if (green > red) {
          if (upper) collar++;
          if (skin) bleed++;
        }
      }
      if (bodyId === 'body_apron' && y > 0.11 && y < 0.41) {
        trousers++;
        if (skin) bleed++;
      }
      if (upper) shirt++;
      if (shoe) shoes++;
      if (hairPixel) hairPixels++;
      if (eye) eyes++;
      if ((skin && (bottom || upper || shoe || eye || hairPixel)) ||
          (bottom && (upper || shoe || y > (kid ? 0.52 : 1)))) bleed++;
      if (bottom) pants++;
      if (skin && Math.abs(y - eyeY) < 0.09 && x < 0.12) {
        face++;
        swatches.forEach((pixels, index) => {
          lumas[index] = (lumas[index] ?? 0) + (pixels[i] ?? 0) + (pixels[i + 1] ?? 0) + (pixels[i + 2] ?? 0);
        });
      }
    }
    // Also check that each accessory renders from a useful viewing angle.
    const countChanges = (a: Uint8Array, b: Uint8Array) => a.reduce((n, v, i) => n + Number(v !== b[i]), 0);
    const frames = countChanges(light, draw('skin_light', 'accent_navy', ['acc_glasses']));
    const cap = countChanges(light, draw('skin_light', 'accent_navy', ['acc_cap']));
    camera.position.z = -4;
    camera.lookAt(0, 0, 0);
    const pack = countChanges(draw('skin_light', 'accent_navy'), draw('skin_light', 'accent_navy', ['acc_backpack']));
    camera.position.set(0, 0, 4);
    camera.lookAt(0, 0, 0);
    rows.push({ bodyId, face, neck, untintedNeck, collar, trousers, pants, bleed,
      eyes, hairPixels, shoes, shirt, lumas, frames, cap, pack });
  }
  const seating = await inspectSeating(loader);
  loader.dispose();
  renderer.dispose();
  return { rows, seating, floor: frogBox.min.y, height: frogBox.max.y - frogBox.min.y };
}

async function inspectSeating(loader: GlbAssetLoader) {
  await loader.preload(['prop_sofa']);
  const room = buildFamilyHouseLivingScene();
  const registry = new DisposableRegistry();
  const built = buildSceneFromDescriptor(room, (id) => loader.get(id), registry, undefined, { texturesBaseUrl: null });
  const scene = new THREE.Scene();
  const actors = new Map<string, ActorState>();
  const snapshot = makeTestSnapshot({ actors: ['body_child', 'body_work_shirt'].map((bodyId, index) => ({
    appearance: { ...DEFAULT_APPEARANCE, bodyId, hairId: 'hair_side_part' },
    id: index ? 'papa' : 'player', kind: index ? 'npc' : 'player', position: { x: 100, y: 250 },
    heading: 0, animation: 'idle',
  })) });
  reconcileActorsState(scene, built, room, snapshot, actors, loader, 0, true, () => undefined);
  const results = [];
  for (const actor of actors.values()) {
    const id = actor.id === 'player' ? 'living_sofa' : 'living_papa_sofa_seat';
    const request: TownActionRequest = {
      version: TOWN_ACTION_CONTRACT_VERSION, action: 'sit', mode: 'sustained',
      actor: { kind: 'actor', id: actor.id }, roomId: room.id, target: { kind: 'spot', id },
      actionId: id, gear: [], partner: null, vessel: null, contacts: [],
    };
    const targetInfo = resolveActionTargetInfo({ request, descriptor: room, builtScene: built,
      actors, dynamicItems: new Map(), actorState: actor, partnerState: null });
    const legBones = resolveLegBones(actor.rig);
    const extraRestQuats = new WeakMap<THREE.Bone, THREE.Quaternion>();
    recordLegRestQuats(actor.rig, legBones, extraRestQuats);
    applyActionPoseFrame({
      kind: 'sit', request, actor, targetInfo, actorDims: measureRigDimensions(actor.rig),
      partner: null, partnerSeated: null, partnerDims: null, actorSeated: null,
      startActorPos: actor.position, startActorYaw: actor.yaw, legBones, extraRestQuats,
      boundClip: null, mixerAction: null, builtScene: built,
    }, 1);
    const position = (bone: THREE.Bone | null) => {
      if (!bone) throw new Error('Missing leg joint on ' + actor.id);
      return bone.getWorldPosition(new THREE.Vector3());
    };
    const front = targetInfo.cushionFrontZ;
    if (front === undefined) throw new Error('Missing sofa cushion');
    results.push({ id, rootY: actor.position.y, hipY: position(actor.rig.hipsBone).y,
      footClearance: position(actor.rig.rightFootBone).z - front,
      kneeClearance: position(legBones.rightLeg).z - front });
  }
  for (const actor of actors.values()) actor.registry.disposeAll();
  registry.disposeAll();
  return results;
}
