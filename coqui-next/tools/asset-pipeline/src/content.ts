import { expect, isMissing, json, list, object, read, repo, string } from "./io.ts";
import type { ModelRow } from "./models.ts";
import { handheld, mobile, plannedAudioKeys, rooms, sceneRooms, spikeAudioKeys } from "./profile.ts";

const townRoot = "content/town/es/";
const dictionaryRoot = "coqui/app/assets/dictionary/";
const fontRoot = "coqui-next/packages/core/ui/fonts/";

export interface Asset {
  path: string;
  bytes: Buffer;
  component: string;
}

function source(path: string, destination: string, component: string): Asset {
  return { path: destination, bytes: read(repo, path), component };
}

function town(path: string, component = "town"): Asset {
  return source(townRoot + path, "town/es/" + path, component);
}

export const fontFamilies = [
  { id: "atkinson-hyperlegible-next", name: "Atkinson Hyperlegible Next", prefix: "AtkinsonHyperlegibleNext", variants: ["400", "500", "600", "700", "800"] },
  { id: "bricolage-grotesque", name: "Bricolage Grotesque", prefix: "BricolageGrotesque", variants: ["700", "800", "Display-800"] },
  { id: "lexend", name: "Lexend", prefix: "Lexend", variants: ["400", "500"] },
  { id: "literata", name: "Literata", prefix: "Literata", variants: ["400", "500", "600", "Italic-400"] },
  { id: "noto-sans-arabic", name: "Noto Sans Arabic", prefix: "NotoSansArabic", variants: ["500", "700"] },
];

export function uiFonts() {
  return fontFamilies.flatMap(({ id, prefix, variants }) => variants.map((variant) => {
    const file = `${prefix}${variant === "Display-800" || variant === "Italic-400" ? "" : "-"}${variant}.ttf`;
    const asset = source(fontRoot + file, "fonts/" + file, id);
    expect(asset.bytes.length > 12 && asset.bytes.readUInt32BE(0) === 0x00010000, `Invalid TrueType file: ${file}`);
    return asset;
  }));
}

export function verbatimNotices(): Asset[] {
  return [
    source(dictionaryRoot + "NOTICE.md", "notices/dictionary-NOTICE.md", "dictionary"),
    ...fontFamilies.map(({ id }) => source(fontRoot + `LICENSE-${id}.txt`, `notices/OFL-${id}.txt`, id)),
  ];
}

export function dictionary() {
  return source(dictionaryRoot + "es-en.tsv", "dictionary/es-en.tsv", "dictionary");
}

function checkMp3(bytes: Buffer, key: string): void {
  let frame = 0;
  if (bytes.toString("ascii", 0, 3) === "ID3") {
    expect(bytes.length >= 10 && bytes.subarray(6, 10).every((value) => value < 128), `Invalid ID3 tag: ${key}`);
    frame = 10 + bytes.subarray(6, 10).reduce((size, value) => size * 128 + value, 0);
    if (bytes.readUInt8(5) & 0x10) frame += 10;
  }
  expect(frame + 4 <= bytes.length, `Missing MP3 frame: ${key}`);
  const header = bytes.readUInt32BE(frame);
  const bitrate = (header >>> 12) & 15;
  expect((header >>> 21) === 0x7ff && ((header >>> 19) & 3) !== 1 && ((header >>> 17) & 3) === 1 &&
    bitrate > 0 && bitrate < 15 && ((header >>> 10) & 3) !== 3, `Invalid MP3 frame: ${key}`);
}

export function dayOneAudio() {
  const manifest = town("audio_manifest.json");
  const rules = town("dialogue_rules.json");
  const turns = town("house_v4_turns.json");
  const clips = object(object(json(manifest.bytes), "audio manifest")["clips"], "recorded clip catalog");
  const beats = new Set<string>();
  for (const item of list(object(json(turns.bytes), "V4 turns")["slots"], "V4 turn slots")) {
    for (const value of Object.values(object(object(item, "slot")["modelLineKeys"], "V4 model-line keys"))) {
      beats.add(string(value, "V4 model-line beat"));
    }
  }
  const remaining = new Set(beats);
  const selected = new Set(spikeAudioKeys);
  for (const item of list(object(json(rules.bytes), "dialogue")["rules"], "dialogue rules")) {
    const rule = object(item, "rule");
    const criteria = object(rule["criteria"], "rule criteria");
    const beat = criteria["beat"];
    const matchesBeat = typeof beat === "string" && beats.has(beat) && criteria["quest"] === "house_v4";
    if (rule["clipId"] === undefined) continue;
    if (matchesBeat) remaining.delete(beat);
    if (matchesBeat || criteria["building"] === "family_house" || criteria["quest"] === "house_v4" ||
        (typeof criteria["room"] === "string" && criteria["room"].startsWith("family_house_"))) {
      selected.add(string(rule["clipId"], "rule clip"));
    }
  }
  expect(beats.size > 0 && remaining.size === 0, `V4 model-line beats missing recorded clip references: ${[...remaining].join(", ")}`);
  for (const id of Object.keys(clips)) if (id.startsWith("a1_house_v4_")) selected.add(id);
  const assets = new Map<string, Asset>();
  const planned: string[] = [];
  const recorded: Record<string, string> = {};
  for (const key of [...selected].sort()) {
    const clip = object(clips[key], `audio entry ${key}`);
    const path = string(clip["path"], key);
    expect(/^audio\/es-PR\/[\w-]+\.mp3$/.test(path), `Invalid Town MP3 path: ${path}`);
    let asset: Asset;
    try {
      asset = town(path, "day-one-audio");
    } catch (error) {
      if (!isMissing(error) || !plannedAudioKeys.has(key) || spikeAudioKeys.has(key)) throw error;
      planned.push(key);
      continue;
    }
    expect(!plannedAudioKeys.has(key), `Recording now exists for ${key}. Remove it from plannedAudioKeys and regenerate.`);
    checkMp3(asset.bytes, key);
    assets.set(asset.path, asset);
    recorded[key] = asset.path;
  }
  expect(planned.length === plannedAudioKeys.size, "Planned audio exception no longer matches the canonical rules");
  return { recorded, planned, assets: [manifest, rules, turns, ...assets.values()] };
}

export function releaseAudio() {
  const base = dayOneAudio();
  const houseIds = new Set(rooms.map(({ id }) => id));
  const houseItems = new Set(rooms.flatMap(({ file }) =>
    list(object(json(town(file).bytes), file)["touchAreas"], "house touch areas")
      .map((area) => object(area, "touch area")["itemId"])));
  const npcs = object(json(town("npcs.json").bytes), "NPCs");
  const family = new Set(list(npcs["npcs"], "NPCs").map((entry) => object(entry, "NPC"))
    .filter((npc) => npc["homeBuildingId"] === "family_house").map((npc) => npc["id"]));
  const selected = new Set(Object.keys(base.recorded));
  const rules = object(json(town("dialogue_rules.json").bytes), "dialogue rules");
  for (const entry of list(rules["rules"], "dialogue rules")) {
    const rule = object(entry, "rule");
    const { building, room, targetRoom, speaker, itemId, level } = object(rule["criteria"], "rule criteria");
    if (typeof rule["clipId"] !== "string" || (level !== undefined && level !== "a1")) continue;
    if (building !== undefined && building !== "family_house") continue;
    if (room !== undefined && (typeof room !== "string" || !houseIds.has(room))) continue;
    if (targetRoom !== undefined && (typeof targetRoom !== "string" || !houseIds.has(targetRoom))) continue;
    if (building !== "family_house" && room === undefined && targetRoom === undefined &&
        (speaker !== undefined ? !family.has(speaker) : itemId !== undefined && !houseItems.has(itemId))) continue;
    selected.add(rule["clipId"]);
  }
  const items = object(json(town("items.json").bytes), "items");
  for (const entry of list(items["items"], "items")) {
    const item = object(entry, "item");
    if (!houseItems.has(item["id"]) || item["forms"] === undefined) continue;
    const clipId = object(item["forms"], "item forms")["clipId"];
    if (typeof clipId === "string") selected.add(clipId);
  }
  const catalog = object(json(town("audio_manifest.json").bytes), "Town audio manifest");
  const clips = object(catalog["clips"], "Town audio clips");
  const starter = new Map<string, Asset>();
  const optional = new Map<string, Asset>();
  for (const [id, entry] of Object.entries(clips).sort(([a], [b]) => a < b ? -1 : Number(a > b))) {
    const clip = object(entry, id);
    const path = string(clip["path"], id);
    expect(/^audio\/es-PR\/[\w-]+\.mp3$/.test(path), `Invalid Town MP3 path: ${path}`);
    if (!clip["recordedVoice"]) continue;
    const asset = source(townRoot + path, townRoot + path, "day-one-audio");
    checkMp3(asset.bytes, id);
    expect(!starter.has(asset.path) && !optional.has(asset.path), `Duplicate recorded Town MP3: ${path}`);
    (selected.has(id) ? starter : optional).set(asset.path, asset);
  }
  for (const path of Object.values(base.recorded)) {
    expect(starter.has("content/" + path), `M16 recording missing from the release: ${path}`);
  }
  return { starter: [...starter.values()], optional: [...optional.values()] };
}

export function validateRoomBudget(id: string, modelTriangles: number): void {
  expect(Number.isSafeInteger(modelTriangles) && modelTriangles > 0 && modelTriangles <= mobile.maxVisibleTriangles,
    `${id} has ${String(modelTriangles)} model triangles, limit ${String(mobile.maxVisibleTriangles)}`);
}

export function sceneBudgets(starter: ModelRow[], extended: ModelRow[]) {
  const starterById = new Map(starter.map((row) => [row.id, row]));
  const all = new Map([...starter, ...extended].map((row) => [row.id, row]));
  const playerTriangles = ["body_", "hair_"].reduce((total, prefix) => total +
    Math.max(...starter.filter(({ id }) => id.startsWith(prefix)).map(({ triangles }) => triangles)), 0);
  const heldPropTriangles = Math.max(...handheld.map((id) => {
    const row = starterById.get(id);
    expect(row, `Held prop missing from the starter pack: ${id}`);
    return row.triangles;
  }));
  return Object.entries(sceneRooms).map(([id, placements]) => {
    const house = rooms.some((room) => room.id === id);
    const modelTriangles = Object.entries(placements).reduce((sum, [model, count]) => {
      const row = (house ? starterById : all).get(model);
      expect(row, `${id} references unavailable model ${model}`);
      return sum + row.triangles * count;
    }, playerTriangles + heldPropTriangles);
    validateRoomBudget(id, modelTriangles);
    return { id, modelTriangles, playerTriangles, heldPropTriangles };
  });
}

export function houseRooms(rows: ModelRow[]) {
  const byId = new Map(rows.map((row) => [row.id, row]));
  function triangles(id: string): number {
    const row = byId.get(id);
    expect(row, `Model is missing from provenance: ${id}`);
    return row.triangles;
  }
  // Every room can load any permitted avatar and carry a prop across the threshold.
  const player = ["body_", "hair_"].reduce((total, type) =>
    total + Math.max(...rows.filter((row) => row.id.startsWith(type)).map((row) => row.triangles)), 0);
  expect(Number.isFinite(player) && player > 0, "Missing player avatar models");
  const held = Math.max(...handheld.map(triangles));
  return rooms.map(({ id, file, placements }) => {
    const asset = town(file);
    const contents = object(json(asset.bytes), id);
    expect(contents["id"] === id && contents["buildingId"] === "family_house" && contents["level"] === "a1", `Unexpected room: ${file}`);
    const slots = new Map<string, number>();
    for (const area of list(contents["touchAreas"], "touch areas")) {
      const prop = object(area, "touch area")["propId"];
      if (prop === undefined) continue;
      const key = string(prop, "touch area prop");
      slots.set(key, (slots.get(key) ?? 0) + 1);
    }
    for (const [model, count] of placements) slots.set(model, Math.max(count, slots.get(model) ?? 0));
    const models = [...slots.keys()].sort().map((model) => {
      const count = slots.get(model) ?? 0;
      return { model, count, triangles: triangles(model) * count };
    });
    const modelTriangles = models.reduce((sum, item) => sum + item.triangles, player + held);
    validateRoomBudget(id, modelTriangles);
    return { asset, budget: { id, models, playerTriangles: player, heldPropTriangles: held, modelTriangles } };
  });
}
