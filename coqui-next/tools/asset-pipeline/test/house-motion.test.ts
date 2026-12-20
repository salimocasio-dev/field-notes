import assert from "node:assert/strict";
import { test } from "node:test";
import { Document, NodeIO } from "@gltf-transform/core";
import { AnimationClip, NormalAnimationBlendMode } from "three";
import { compatibleBodies, extractMotion, motionId, motionKeys } from "../src/house-motion.ts";
import { cueIndex } from "../src/house-pack.ts";

void test("a cue can reuse a motion across steps but cannot duplicate it or shadow another step", () => {
  const rows = Array.from({ length: 30 }, (_, i) => ({
    fromStep: "step" + String(i), sources: [motionKeys[i] ?? "actions/Drink water"],
  }));
  const steps = new Set(rows.map((row) => row.fromStep));
  const index = cueIndex(rows, steps);
  assert.equal(new Set(Object.values(index).flat()).size, 21);
  assert.deepEqual(index["step29"], ["house_drink_water"]);
  assert.throws(() => cueIndex([...rows, rows[0]], steps), /duplicate house step/);
  assert.throws(() => cueIndex([{ fromStep: "step0", sources: ["actions/Sit", "actions/Sit"] }], steps), /duplicate motion/);
  assert.throws(() => motionId("scenes/unknown"), /Unknown/);
});

void test("binding refuses partial or reordered skeletons even with matching names", () => {
  const joints = ["Hips", "Hand"];
  assert.deepEqual(compatibleBodies(joints, [{ id: "child", joints }]), ["child"]);
  for (const wrong of [["Hand", "Hips"], ["Hips"], []]) {
    assert.throws(() => compatibleBodies(joints, [{ id: "child", joints: wrong }]), /Incompatible/);
  }
});

async function fixture() {
  const doc = new Document();
  const buffer = doc.createBuffer();
  const scene = doc.createScene();
  const hip = doc.createNode("Hips");
  const prop = doc.createNode("tumbler");
  const face = doc.createNode("face");
  scene.addChild(hip).addChild(prop).addChild(face);
  face.setSkin(doc.createSkin().addJoint(hip));
  const position = doc.createAccessor().setBuffer(buffer).setType("VEC3").setArray(new Float32Array([0, 0, 0]));
  const target = doc.createPrimitiveTarget("Smile").setAttribute("POSITION", position);
  const primitive = doc.createPrimitive().setAttribute("POSITION", position).addTarget(target);
  face.setMesh(doc.createMesh().addPrimitive(primitive).setExtras({ targetNames: ["Smile"] }));
  // A tiny embedded image exercises the portable workshop input requirement.
  doc.createTexture().setImage(new Uint8Array([1, 2, 3, 4])).setMimeType("image/png");
  const clip = doc.createAnimation("Drink water");
  const time = doc.createAccessor().setBuffer(buffer).setType("SCALAR").setArray(new Float32Array([0, 0.25, 2]));
  for (const node of [hip, prop, face]) {
    const morph = node === face;
    const values = morph ? [0, 1, 0] : [0, 0, 0, 1, 2, 3, 4, 5, 6];
    const output = doc.createAccessor().setBuffer(buffer).setType(morph ? "SCALAR" : "VEC3").setArray(new Float32Array(values));
    const sampler = doc.createAnimationSampler().setInput(time).setOutput(output);
    clip.addSampler(sampler).addChannel(doc.createAnimationChannel().setTargetNode(node)
      .setTargetPath(morph ? "weights" : "translation").setSampler(sampler));
  }
  return Buffer.from(await new NodeIO().writeBinary(doc));
}

void test("motion keeps exact times, named morph and vessel tracks without copying demonstration geometry", async () => {
  const bytes = await fixture();
  const roles = new Map([["kid", [{ id: "child", joints: ["Hips"] }]]]);
  const result = await extractMotion(bytes, "actions/Drink water", "Drink water", roles);
  const actor = result.actors[0];
  assert.ok(actor);
  const clip = AnimationClip.parse({ name: result.name, duration: result.duration, tracks: actor.tracks,
    uuid: result.id, blendMode: NormalAnimationBlendMode });
  assert.equal(clip.validate(), true);
  assert.equal(clip.duration, 2);
  assert.deepEqual(clip.tracks.map((track) => track.name), ["Hips.position"]);
  assert.deepEqual(actor.tracks[0]?.times, [0, 0.25, 2]);
  assert.deepEqual(actor.morphs[0]?.morphs, ["Smile"]);
  assert.deepEqual(actor.morphs[0].values, [0, 1, 0]);
  assert.equal(result.props[0]?.name, "tumbler.position");
  assert.deepEqual(result.contacts[0], { event: "sip", seconds: 1.12 });
  assert.doesNotMatch(JSON.stringify(result), /meshes|images|buffers|materials/);
  await assert.rejects(extractMotion(bytes, "actions/Drink water", "Other", roles), /Unexpected workshop animation/);
});
