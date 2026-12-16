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
const modelEntries = Object.entries(object(raw["models"], "model profile")).sort(([a], [b]) => a < b ? -1 : Number(a > b));
expect(modelEntries.length > 0, "No models in profile");

export const models = modelEntries.map(([id, value]) => {
  expect(/^[a-z0-9_]+$/.test(id), `Invalid model key: ${id}`);
  const row = object(value, id);
  const original = safePath(string(row["original"], id));
  const input = row["input"];
  expect(original.endsWith(`/${id}.glb`) && (input === "original" || input === "spike"), `Invalid model source: ${id}`);
  return { id, original, input };
});

const rawRooms = object(raw["spikeRooms"], "spike rooms");
expect(Object.keys(rawRooms).sort().join(",") === house.join(","), "Expected all six family-house rooms");
export const rooms = house.map((id) => ({
  id,
  file: `rooms/${id}.json`,
  placements: Object.entries(object(rawRooms[id], id)).map(([id, count]) => [id, integer(count, id, 1)] as const),
}));

function stringSet(value: unknown, label: string): Set<string> {
  const values = list(value, label).map((item) => string(item, label));
  const result = new Set(values);
  expect(result.size === values.length && result.size > 0, `Invalid key list: ${label}`);
  return result;
}

export const spikeAudioKeys = stringSet(raw["spikeAudioKeys"], "spike audio keys");
export const plannedAudioKeys = stringSet(raw["plannedAudioKeys"], "planned audio keys");
export const handheld = ["prop_banana", "prop_glass_juice", "prop_water_bottle"];
