import { NodeIO } from "@gltf-transform/core";
import type { AnimationChannel } from "@gltf-transform/core";
import { AnimationClip, Mesh, NormalAnimationBlendMode, SkinnedMesh, Texture } from "three";
import type { Object3D } from "three";
import { GLTFLoader } from "three/addons/loaders/GLTFLoader.js";
import { MeshoptDecoder } from "three/addons/libs/meshopt_decoder.module.js";
import type * as StageModule from "@coqui/town-stage";
import { inspectWorkshopRig } from "./glb.ts";
import { at, expect, list, string } from "./io.ts";

// Workshop timeline landmarks, in normalized source time (porch, interact,
// sit, rest, wash and patio). Ball flights use seconds in each 2.1 s half.
const handoff = { meet: 0.35, transfer: 0.435 };
const sip = { sip: 0.56, lower: 0.601 };
const ball = { release: 0.92 / 4.2, catch: 1.5 / 4.2, return: 3.02 / 4.2, receive: 3.6 / 4.2 };
const seat = { seated: 0.347, rise: 0.706 };
const landmarks: Readonly<Record<string, Record<string, number>>> = {
  "actions/Offer": { offer: 0.48 },
  "actions/Water plants": { pour: 0.52, recover: 0.592 },
  "actions/Drink water": sip,
  "actions/Drink juice": sip,
  "actions/Pick up": { lift: 0.09 },
  "actions/Put down": { release: 0.48 },
  "actions/Close": { closed: 0.62 },
  "actions/Open": { opened: 0.67 },
  "actions/Eat guineo": { bite: 0.694 },
  "actions/Sit": seat,
  "actions/Seated": { hold: 0 },
  "actions/Wash hands": { wet: 0.194, scrub: 0.347, rinse: 0.714 },
  "actions/Go to bed": { seated: 0.4, reclined: 0.936 },
  "actions/Sleep": { hold: 0 },
  "scenes/el-vaso-de-agua": handoff,
  "scenes/para-papi": { ...handoff, sip: 0.772, lower: 0.863 },
  "scenes/un-guineo-para-papi": handoff,
  "scenes/la-silla": seat,
  // Two excerpts of the Sit clip covering its first 51% in different windows.
  "scenes/el-sofa": { mamaSeated: seat.seated * 0.54 / 0.51, papaSeated: 0.41 + seat.seated * 0.59 / 0.51 },
  "scenes/la-bola-grande": ball,
  "scenes/la-bola-pequena": ball,
};

export const motionKeys = Object.keys(landmarks);
export function motionId(key: string) {
  expect(Object.hasOwn(landmarks, key), "Unknown house motion");
  return "house_" + key.slice(key.indexOf("/") + 1).toLowerCase().replaceAll(/[ -]/g, "_");
}

export interface BodyRig {
  id: string;
  joints: string[];
}

export function compatibleBodies(joints: string[], rigs: BodyRig[]) {
  expect(joints.length > 0 && rigs.length > 0, "Missing motion rig");
  return rigs.map((rig) => {
    expect(joints.length === rig.joints.length && joints.every((name, i) => name === rig.joints[i]),
      `Incompatible motion skeleton: ${rig.id}`);
    return rig.id;
  });
}

// Emit Three.js AnimationClip.parse track data. Keep morph channels separate
// so a grip or hair curve never drives an unrelated mesh with the same name.
function samples(channel: AnimationChannel, name: string) {
  const path = channel.getTargetPath();
  const sampler = channel.getSampler();
  const input: unknown = sampler?.getInput()?.getArray();
  const output: unknown = sampler?.getOutput()?.getArray();
  expect(input instanceof Float32Array && output instanceof Float32Array && sampler?.getInterpolation() === "LINEAR", "Expected linear workshop samples");
  const times = [...input];
  const values = [...output];
  expect(times.length > 0 && times.every((t, i) => Number.isFinite(t) && t >= 0 && t > (times[i - 1] ?? -1)) &&
    values.every(Number.isFinite), "Invalid workshop keyframes");
  const morphs = path === "weights"
    ? list(channel.getTargetNode()?.getMesh()?.getExtras()["targetNames"], "morph names").map((v) => string(v, "morph"))
    : [];
  const width = path === "weights" ? morphs.length : path === "rotation" ? 4 : 3;
  expect(width > 0 && values.length === times.length * width, "Mismatched motion sample width");
  const property = path === "weights" ? "morphTargetInfluences" : path === "rotation" ? "quaternion" :
    path === "translation" ? "position" : "scale";
  const type = path === "weights" ? "number" : path === "rotation" ? "quaternion" : "vector";
  return { name: name + "." + property, type, times, values, ...(morphs.length ? { morphs } : {}) };
}

export async function extractMotion(bytes: Buffer, key: string, clipName: string,
  roles: ReadonlyMap<string, BodyRig[]>, townId?: string) {
  inspectWorkshopRig(bytes, true);
  const root = (await new NodeIO().readBinary(bytes)).getRoot();
  const animations = root.listAnimations();
  const clip = at(animations, 0, "workshop animation");
  expect(animations.length === 1 && clip.getName() === clipName, "Unexpected workshop animation");
  const scene = key.startsWith("scenes/");
  const cast = scene ? list(clip.getExtras()["cast"], "scene cast") : [townId === undefined ? "kid" : "action"];
  const actors = root.listSkins().map((skin, i) => {
    const prefix = scene ? `cast${String(i)}_` : "";
    const role = string(at(cast, i, "role"), "actor role");
    const joints = skin.listJoints().map((node) => {
      expect(node.getName().startsWith(prefix), "Wrong cast skeleton");
      return node.getName().slice(prefix.length);
    });
    const candidates = roles.get(role) ?? [];
    return { role, prefix, joints, bodies: townId === undefined ? compatibleBodies(joints, candidates) :
      candidates.filter((rig) => rig.joints.length === joints.length &&
        rig.joints.every((joint, index) => joint === joints[index])).map((rig) => rig.id),
      tracks: new Array<ReturnType<typeof samples>>(), morphs: new Array<ReturnType<typeof samples>>() };
  });
  expect(actors.length === cast.length, "Unbound workshop cast");
  const props = [];
  let duration = 0;
  for (const channel of clip.listChannels()) {
    const raw = string(channel.getTargetNode()?.getName(), "motion node");
    const actor = actors.find(({ prefix }) => raw.startsWith(prefix));
    const name = raw.slice(actor?.prefix.length ?? 0);
    const track = samples(channel, name);
    duration = Math.max(duration, track.times.at(-1) ?? 0);
    if (track.morphs) {
      expect(actor, "Unbound workshop morph");
      actor.morphs.push(track);
    } else if (actor?.joints.includes(name)) actor.tracks.push(track);
    else props.push(townId === undefined ? track : { ...track, name: raw + track.name.slice(name.length) });
  }
  expect(duration > 0 && actors.every((actor) => actor.tracks.length > 0), "Empty actor motion");
  const contacts = Object.entries(landmarks[key] ?? {}).map(([event, fraction]) => ({ event, seconds: fraction * duration }));
  return { id: townId ?? motionId(key), name: clipName, duration, contacts, actors, props };
}

function isMesh(node: Object3D): node is Mesh {
  return node instanceof Mesh;
}

// Check the actual decompressed skeletons with the stage's public binder.
// WebP headers and sizes are checked by inspectModel. This CPU-only pass
// needs no image decoder or GPU and cannot fetch external textures.
export async function verifyBindings(stage: typeof StageModule, bodies: ReadonlyMap<string, Buffer>,
  motions: Awaited<ReturnType<typeof extractMotion>>[]) {
  const loader = new GLTFLoader().setMeshoptDecoder(MeshoptDecoder).register(() => ({
    name: "EXT_texture_webp", loadTexture: () => Promise.resolve(new Texture()),
  }));
  let embedded = 0;
  let shared = 0;
  for (const [id, bytes] of bodies) {
    const { scene, animations } = await loader.parseAsync(Uint8Array.from(bytes).buffer, "");
    try {
      const check = (clip: AnimationClip) => {
        const bound = stage.bindActionClipToRig(clip, scene);
        expect(clip.validate() && bound?.durationSec === clip.duration && bound.preservedTracks.total === clip.tracks.length,
          `Incomplete clip binding: ${id} / ${clip.name}`);
      };
      for (const clip of animations) {
        check(clip);
        embedded++;
      }
      for (const motion of motions) {
        for (const actor of motion.actors) {
          if (!actor.bodies.includes(id)) continue;
          const clip = AnimationClip.parse({ name: motion.name, duration: motion.duration, tracks: actor.tracks,
            uuid: motion.id + "-" + actor.role, blendMode: NormalAnimationBlendMode });
          check(clip);
          shared++;
        }
      }
    } finally {
      scene.traverse((mesh) => {
        if (!isMesh(mesh)) return;
        mesh.geometry.dispose();
        for (const material of Array.isArray(mesh.material) ? mesh.material : [mesh.material]) {
          for (const value of Object.values(material)) if (value instanceof Texture) value.dispose();
          material.dispose();
        }
        if (mesh instanceof SkinnedMesh) mesh.skeleton.dispose();
      });
    }
  }
  return { embedded, shared };
}
