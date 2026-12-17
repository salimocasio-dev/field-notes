import { expect, integer, json, list, object, packageRoot, read, safePath, string } from "./io.ts";

export const mobile = {
  maxDevicePixelRatio: 1.5,
  shadowMapEnabled: false,
  floatPmremEnabled: false,
  maxConcurrentGlbs: 6,
  maxVisibleTriangles: 50_000,
  maxTextureEdge: 512,
} as const;

const house = ["bathroom", "bedroom", "front", "kitchen", "living", "patio"].map((room) => `family_house_${room}`);
const raw = object(json(read(packageRoot, "profile.json")), "asset profile");
function modelProfile(key: string, count: number) {
  const entries = Object.entries(object(raw[key], key)).sort(([a], [b]) => a < b ? -1 : Number(a > b));
  expect(entries.length === count, `Expected ${String(count)} models in ${key}`);
  return entries.map(([id, value]) => {
    expect(/^[a-z0-9_]+$/.test(id), `Invalid model key: ${id}`);
    const row = object(value, id);
    const original = safePath(string(row["original"], id));
    const input = row["input"];
    expect(original.endsWith(`/${id}.glb`) && (input === "original" || (key === "models" && input === "spike")), `Invalid model source: ${id}`);
    return { id, original, input };
  });
}

export const models = modelProfile("models", 75);
export const extendedModels = modelProfile("extendedModels", 29);
expect(extendedModels.every(({ id }) => models.every((model) => model.id !== id)), "Starter and extended model pools overlap");

const rawRooms = object(raw["spikeRooms"], "spike rooms");
expect(Object.keys(rawRooms).sort().join(",") === house.join(","), "Expected all six family-house rooms");
export const rooms = house.map((id) => ({
  id,
  file: `rooms/${id}.json`,
  placements: Object.entries(object(rawRooms[id], id)).map(([id, count]) => [id, integer(count, id, 1)] as const),
}));

const sceneEntries = Object.entries(object(raw["sceneRooms"], "Town scene placements"));
expect(sceneEntries.length === 23 && house.every((id) => sceneEntries.some(([room]) => room === id)),
  "Expected 23 active Town rooms, including all six family-house rooms");
export const sceneRooms = Object.fromEntries(sceneEntries.map(([room, placements]) => [
  room, Object.fromEntries(Object.entries(object(placements, room)).map(([id, count]) => [id, integer(count, id, 1)])),
]));

function stringSet(value: unknown, label: string): Set<string> {
  const values = list(value, label).map((item) => string(item, label));
  const result = new Set(values);
  expect(result.size === values.length && result.size > 0, `Invalid key list: ${label}`);
  return result;
}

export const spikeAudioKeys = stringSet(raw["spikeAudioKeys"], "spike audio keys");
export const plannedAudioKeys = stringSet(raw["plannedAudioKeys"], "planned audio keys");
export const handheld = ["prop_banana", "prop_glass_juice", "prop_water_bottle"];
