import { parseGlb } from "./glb.ts";
import { extractMotion, motionId, motionKeys } from "./house-motion.ts";
import type { BodyRig } from "./house-motion.ts";
import { workshopFile } from "./house.ts";
import { at, expect, fingerprint, json, list, object } from "./io.ts";
import type { TownBlobs } from "./town-catalog.ts";
import type { scanTownSources } from "./town-sources.ts";

type Extracted = Awaited<ReturnType<typeof extractMotion>>;
type Track = Extracted["props"][number];

function trackSamples(track: Track) {
  return Buffer.from(JSON.stringify({ type: track.type, times: track.times, values: track.values }));
}

export function indexTownTracks(motion: Extracted, blobs: TownBlobs, houseTracks = new Map<string, string>()) {
  const seen = new Set<string>();
  function reference(scope: string, track: Track) {
    const destination = `${scope}:${track.name}`;
    expect(!seen.has(destination), `Duplicate Town motion destination: ${destination}`);
    seen.add(destination);
    const bytes = trackSamples(track);
    const hash = blobs.add(bytes, "town-workshop");
    expect(blobs.get(hash).equals(bytes), "Incorrect Town track reconstruction");
    const house = houseTracks.get(hash);
    return { name: track.name, hash, ...(track.morphs ? { morphs: track.morphs } : {}), ...(house ? { house } : {}) };
  }
  const roots = new Map<number, Track[]>();
  const props = [];
  for (const track of motion.props) {
    const match = /^actor(\d+)\./.exec(track.name);
    if (match?.[1] !== undefined) {
      const index = Number(match[1]);
      expect(motion.actors[index], "Workshop root targets an unknown actor");
      const tracks = roots.get(index) ?? [];
      tracks.push(track);
      roots.set(index, tracks);
    } else {
      props.push(reference("prop", track));
    }
  }
  const actors = motion.actors.map(({ role, prefix, joints, bodies, tracks, morphs }, index) => ({
    role, prefix, joints, bodies,
    jointsTracks: tracks.map((track) => reference(`actor${String(index)}`, track)),
    morphs: morphs.map((track) => reference(`actor${String(index)}`, track)),
    roots: (roots.get(index) ?? []).map((track) => reference(`actor${String(index)}`, track)),
  }));
  return { id: motion.id, name: motion.name, duration: motion.duration, contacts: motion.contacts, actors, props };
}

export async function collectTownMotion(workshop: string, input: ReturnType<typeof scanTownSources>["motions"],
  models: { id: string; key: string; joints: string[][]; wardrobe?: { body: string } | undefined }[], npcs: Record<string, string>,
  houseMotion: (name: string) => Buffer, blobs: TownBlobs) {
  const eligible = models.filter(({ key, wardrobe }) => /^(bodies|characters|outfits)\/|^island\/(?:marisol|andres|lucia)$/.test(key) ||
    (key.startsWith("island/") && wardrobe !== undefined));
  const picks = new Map<string, BodyRig[]>(Object.entries(npcs).map(([role, id]) => [
    role, eligible.filter((model) => model.id === id).flatMap(({ joints }) => joints.map((names) => ({ id, joints: names }))),
  ]));
  const generic = eligible.flatMap(({ id, joints }) => joints.map((names) => ({ id, joints: names })));
  picks.set("action", generic);
  picks.set("kid", generic.filter(({ id }) => /^town_workshop_bodies_body_(?:child|kid_|toddler)/.test(id)));
  for (const role of ["guest", "traveler", "partner", "server"]) picks.set(role, generic);

  const houseTracks = new Map<string, string>();
  for (const key of motionKeys) {
    const id = motionId(key);
    const pin = object(json(houseMotion(id)), "verified House motion");
    expect(pin["id"] === id, "House motion identifier mismatch");
    const tracks = list(pin["actors"], "House actors").flatMap((entry) => {
      const actor = object(entry, "House actor");
      return [...list(actor["tracks"], "House joint tracks"), ...list(actor["morphs"], "House morph tracks")];
    }).concat(list(pin["props"], "House props"));
    for (const entry of tracks) {
      const track = object(entry, "House track");
      const samples = Buffer.from(JSON.stringify({ type: track["type"], times: track["times"], values: track["values"] }));
      const { sha256 } = fingerprint(samples);
      if (!houseTracks.has(sha256)) houseTracks.set(sha256, id);
    }
  }

  const motions = [];
  let jointTracks = 0;
  let morphTracks = 0;
  let propTracks = 0;
  let rootTracks = 0;
  let actionLoops = 0;
  let actionOnce = 0;
  let sceneOnce = 0;
  for (const entry of input) {
    const bytes = workshopFile(workshop, entry.file);
    const animation = object(at(list(parseGlb(bytes).data["animations"], "reference animations"), 0, "reference clip"), "animation");
    const playback = object(animation["extras"], "reference animation extras")["playback"];
    expect(playback === "once" || playback === "loop", "Unknown reference playback mode");
    if (entry.key.startsWith("scenes/")) {
      expect(playback === "once", "Expected a one-shot staged scene");
      sceneOnce++;
    } else if (playback === "loop") actionLoops++;
    else actionOnce++;
    const extracted = await extractMotion(bytes, entry.key, entry.clip, picks, entry.id);
    expect(extracted.actors.every((actor) => actor.bodies.length > 0 && actor.joints.length === 24),
      `Missing compatible Town role rig: ${entry.id}`);
    const motion = indexTownTracks(extracted, blobs, houseTracks);
    for (const actor of motion.actors) {
      jointTracks += actor.jointsTracks.length;
      morphTracks += actor.morphs.length;
      rootTracks += actor.roots.length;
    }
    propTracks += motion.props.length;
    if (entry.key.startsWith("actions/")) {
      const actor = at(motion.actors, 0, "action actor");
      expect(actor.role === "action" && actor.bodies.filter((id) => id.startsWith("town_workshop_bodies_")).length === 14,
        "Town action must remain compatible with all 14 body bases");
    }
    motions.push({ ...motion, playback });
  }
  expect(jointTracks === 5336 && morphTracks === 104 && propTracks + rootTracks === 1655,
    "Town reference channel totals changed");
  expect(actionLoops === 79 && actionOnce === 27 && sceneOnce === 78, "Town reference playback totals changed");
  const sharedHouseTracks = motions.reduce((sum, motion) => sum + [...motion.props, ...motion.actors.flatMap(
    ({ jointsTracks, morphs, roots }) => [...jointsTracks, ...morphs, ...roots])].filter(({ house }) => house).length, 0);
  expect(sharedHouseTracks > 0, "Missing shared House motion evidence");
  return { motions, counts: { jointTracks, morphTracks, propTracks, rootTracks, sharedHouseTracks, actionLoops, actionOnce, sceneOnce } };
}
