import { existsSync, mkdtempSync, renameSync, rmSync } from "node:fs";
import { dirname, join } from "node:path";
import type * as StageModule from "@coqui/town-stage";
import type * as SceneModule from "@coqui/town-scenes";
import type * as WorldModule from "@coqui/world";
import { compress, maxStarterBytes, stagedEntries } from "./archive.ts";
import { validateRoomBudget } from "./content.ts";
import type { Asset } from "./content.ts";
import { inspectModel } from "./glb.ts";
import { houseOptimizer, parseReport, prepareHouse, verifySource, workshopFile } from "./house.ts";
import { extractMotion, motionId, motionKeys, verifyBindings } from "./house-motion.ts";
import type { BodyRig } from "./house-motion.ts";
import { at, digest, encode, expect, fingerprint, json, list, manifestRoot, object, releaseNoticeRoot, read, repo, safePath, string, write } from "./io.ts";
import { identify } from "./licenses.ts";
import { modelLedgerPath, parseLedger } from "./models.ts";
import { verifyOfflineLoop, withLoader } from "./offline.ts";
import { handheld, mobile, sceneRooms } from "./profile.ts";
import { assemble, verifyRelease } from "./release.ts";

// Private handoff pins. The fixed preparation list authenticates assets;
// the separately pinned map only selects roles and cue associations.
const preparedSha256 = "1bc863a24d81b1ec3640a0f24a0add615b2ee2375c09d36a85ecbc1326eb3d93";
const mapSha256 = "e081f8d0b9b1c2d4624b5b5562374c5c34643342df9775bb7529ef8cabdf8f48";
const manifest = manifestRoot + "house-test.json";
const notice = releaseNoticeRoot + "house-test.md";
const component = "house-workshop";
const npcIds = ["abuela", "abuelo", "mama", "papa", "hermana"];
const animalClips: Readonly<Record<string, string[]>> = {
  ani_cat: ["idle", "stand_up", "walk", "sit_down"],
  ani_dog: ["idle", "walk", "wag"],
  ani_coqui: ["idle", "hop", "call"],
};

export function cueIndex(rows: unknown, steps: Set<string>) {
  const used = new Set<string>();
  const cues = new Map<string, string[]>();
  for (const value of list(rows, "house cues")) {
    const row = object(value, "cue");
    const step = string(row["fromStep"], "cue step");
    expect(steps.has(step) && !cues.has(step), "Unknown or duplicate house step");
    const ids = list(row["sources"], "motion references").map((source) => {
      const key = string(source, "motion reference");
      used.add(key);
      return motionId(key);
    });
    expect(ids.length && new Set(ids).size === ids.length, "Missing or duplicate motion in cue");
    cues.set(step, ids);
  }
  expect(used.size === motionKeys.length && cues.size === 30, "Incomplete house motion map");
  return Object.fromEntries(cues);
}

async function register(workshop: string, prepared: string, gltfpack: string) {
  const inventory = prepareHouse(workshop, prepared, houseOptimizer(gltfpack));
  expect(digest(encode(inventory)) === preparedSha256, "Unrecognized prepared house inventory");
  const mapBytes = workshopFile(workshop, "checks/next-integration/integration-map.json");
  expect(digest(mapBytes) === mapSha256, "Unrecognized house integration map");
  const map = object(json(mapBytes), "integration map");
  const npcs = object(map["npcReferences"], "NPC references");
  const mobileKeys = new Set(list(map["mobileModels"], "mobile models").map((v) => object(v, "model")["source"]));
  const report = workshopFile(workshop, inventory.loaderCheck.file);
  expect(digest(report) === inventory.loaderCheck.sha256, "Loader report changed");
  const sources = parseReport(report);
  const { starter, extended } = parseLedger(read(repo, modelLedgerPath));
  const triangles = new Map<string, number>(starter.map((model) => [model.id, model.triangles]));
  const ids = new Set([...triangles.keys(), ...extended.map((model) => model.id)]);
  const assets: Asset[] = [];
  function add(id: string, path: string, bytes: Buffer) {
    expect(!ids.has(id), "Duplicate house asset ID");
    ids.add(id);
    assets.push({ path, component, bytes });
    return { id, path, ...fingerprint(bytes) };
  }

  const bodies = new Map<string, Buffer>();
  const roles = new Map<string, BodyRig[]>();
  const actors = inventory.assets.filter((asset) => asset.kind === "actor").map((asset) => {
    const { id, source, output } = asset;
    const bytes = read(prepared, output.file);
    expect(digest(bytes) === output.sha256, "Prepared actor changed");
    const model = inspectModel(bytes);
    bodies.set(id, bytes);
    const clips = model.tracks.map((track) => track.name);
    const animal = source.key.startsWith("animals/");
    const role = animal ? source.key.slice("animals/".length) :
      source.key.startsWith("bodies/") ? "kid" : npcIds.find((npc) => npcs[npc] === source.key);
    expect(role && (!animal || mobileKeys.has(source.key)), "Missing actor role");
    const required = animal ? animalClips[role] : ["Idle", "Walk"];
    expect(required?.every((clip) => clips.includes(clip)), "Missing actor clip");
    const joints = at(model.joints, 0, "actor skeleton");
    const group = roles.get(role) ?? [];
    expect(role === "kid" || !group.length, "Duplicate actor role");
    roles.set(role, [...group, { id, joints }]);
    triangles.set(id, model.triangles);
    return { ...add(id, "models/" + id + ".glb", bytes), role, clips, triangles: model.triangles,
      joints: joints.length, sourceSha256: source.sha256 };
  });
  expect(roles.get("kid")?.length === 5 && roles.size === 9, "Incomplete house cast");

  const clipsToBind: Awaited<ReturnType<typeof extractMotion>>[] = [];
  const motions = [];
  for (const key of motionKeys) {
    const row = sources.get(key);
    const [kind, slug] = key.split("/");
    const file = "output/" + (kind === "actions" ? "actions" : "town") + "/" + string(slug, "source") + ".glb";
    expect(row?.["src"] === file, "Unexpected motion path");
    const bytes = workshopFile(workshop, file);
    const { clips, source } = verifySource(row, key, bytes, "optimize");
    expect(clips.length === 1, "Expected one shared motion per reference");
    const motion = await extractMotion(bytes, key, at(clips, 0, "clip"), roles);
    clipsToBind.push(motion);
    const packed = Buffer.from(JSON.stringify(motion));
    const entry = add(motion.id, "motion/" + motion.id + ".json", packed);
    motions.push({ ...entry, sourceSha256: source.sha256, name: motion.name, duration: motion.duration,
      actors: motion.actors.map((actor) => ({ role: actor.role, tracks: actor.tracks.length, morphs: actor.morphs.length })),
      props: motion.props.length, contacts: motion.contacts.length });
  }

  const { rooms, cues, bindings } = await withLoader(async (load) => {
    const scenes = await load("@coqui/town-scenes") as typeof SceneModule;
    const world = await load("@coqui/world") as typeof WorldModule;
    const steps = new Set(Object.keys(world.FAMILY_HOUSE_GRAPH));
    const cues = cueIndex(map["houseCues"], steps);
    const maxOf = (names: string[]) => Math.max(...names.map((id) => triangles.get(id) ?? NaN));
    const player = maxOf(actors.filter((a) => a.role === "kid").map((a) => a.id)) +
      maxOf(starter.filter((a) => a.id.startsWith("hair_")).map((a) => a.id));
    const rooms = scenes.FAMILY_HOUSE_ROOM_IDS.map((id) => {
      const scene = scenes.buildFamilyHouseRoomScene(id);
      expect(scene, "Missing Family House scene");
      const placements = new Map(Object.entries(sceneRooms[id] ?? {}));
      function replace(model: string, count: number, role?: string) {
        expect(placements.get(model) === count, "Unexpected scene model count: " + model);
        placements.delete(model);
        if (role) placements.set(at(roles.get(role) ?? [], 0, "scene role").id, count);
      }
      for (const npc of scene.npcs) {
        replace(npc.bodyModelId, 1, npc.npcId);
        if (npc.hairModelId) replace(npc.hairModelId, 1);
      }
      for (const [model, count] of placements) if (model.startsWith("ani_")) replace(model, count, model);
      const modelTriangles = [...placements].reduce((sum, [model, count]) =>
        sum + count * (triangles.get(model) ?? NaN), player + maxOf(handheld));
      validateRoomBudget(id, modelTriangles);
      return { id, modelTriangles, placements: Object.fromEntries(placements) };
    });
    const stage = await load("@coqui/town-stage") as typeof StageModule;
    const bindings = await verifyBindings(stage, bodies, clipsToBind);
    return { rooms, cues, bindings };
  });

  const profile = { schemaVersion: 1, mobile, actors, motions, rooms, cues, bindings };
  assets.push({ path: "house-profile.json", component, bytes: encode(profile) });
  const noticeBytes = Buffer.from([
    "# Family House offline test", "",
    "Private Coquí workshop models and motion. No public redistribution permission is granted.",
    "The actor models use the project’s existing model library. See [model provenance](paid-meshy-output.md).",
    "The shared animation data comes from the workshop action and scene exports.",
    "The house profile identifies the source and delivered bytes by SHA-256. Demonstration models are excluded.", "",
  ].join("\n"));
  assets.push({ path: "notices/house-test.md", component, bytes: noticeBytes });
  return { assets, noticeBytes, profile, loaderSha256: inventory.loaderCheck.sha256 };
}

export async function buildHouse(models: string, workshop: string, gltfpack: string, destination: string, generate: boolean) {
  expect(!existsSync(destination), "Expected a fresh house destination");
  expect(!process.env["COQUI_CALL_TOKEN_URL"] && !process.env["COQUI_OPTIONAL_MEDIA"], "Disable network services for the house test");
  const scratch = mkdtempSync(join(dirname(destination), ".coqui-house-"));
  try {
    const { assets, profile, noticeBytes, loaderSha256 } = await register(workshop, join(scratch, "prepared"), gltfpack);
    const baseline = join(scratch, "baseline");
    const dist = join(scratch, "dist");
    await assemble(models, baseline, []);
    const before = await compress(stagedEntries(baseline));
    const result = await assemble(models, dist, assets);
    expect(result.journeys.length === 2 && result.journeys.every((j) => j.steps === 85 && j.rooms === 6),
      "Incomplete offline house traversal");
    const after = await compress(stagedEntries(dist));
    const verification = {
      schemaVersion: 1, preparedSha256, loaderSha256, mapSha256,
      files: assets.map(identify), ...result,
      maxStarterBytes, baselineBytes: before.compressedBytes, compressedBytes: after.compressedBytes,
      deltaBytes: after.compressedBytes - before.compressedBytes, sha256: after.sha256,
    };
    const record = encode({ ...verification, profile });
    if (generate) {
      write(repo, manifest, record);
      write(repo, notice, noticeBytes);
    } else {
      expect(read(repo, manifest).equals(record) && read(repo, notice).equals(noticeBytes), "Stale house test registration");
    }

    expect(!existsSync(destination), "House destination appeared during assembly");
    renameSync(dist, destination);
    return { ...result, baselineBytes: before.compressedBytes, compressedBytes: after.compressedBytes, deltaBytes: verification.deltaBytes };
  } finally {
    rmSync(scratch, { recursive: true, force: true });
  }
}

// Verify a previously assembled private tree from public pins alone.
// A rewritten receipt inside the tree is never its own trust anchor.
export async function checkHouse(root: string) {
  const pins = object(json(read(repo, manifest)), "house test manifest");
  const assets = list(pins["files"], "house files").map((value) => {
    const row = object(value, "house file");
    const path = safePath(string(row["path"], "house path"));
    const asset = { path, component, bytes: read(root, path) };
    expect(encode(identify(asset)).equals(encode(row)), "House asset mismatch: " + path);
    return asset;
  });
  expect(read(root, "house-profile.json").equals(encode(pins["profile"])) &&
    read(root, "notices/house-test.md").equals(read(repo, notice)), "House profile or notice drift");
  const result = verifyRelease(root, assets);
  const measured = await compress(stagedEntries(root));
  expect(measured.sha256 === pins["sha256"] && measured.compressedBytes === pins["compressedBytes"],
    "House archive differs from reference build");
  const journeys = await verifyOfflineLoop(root);
  expect(encode(journeys).equals(encode(pins["journeys"])), "House traversal changed");
  return { ...result, journeys, compressedBytes: measured.compressedBytes };
}
