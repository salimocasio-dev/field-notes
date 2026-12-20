import { lstatSync, readdirSync, readlinkSync } from "node:fs";
import { join } from "node:path";
import { inspectInput } from "./glb.ts";
import { parseReport, workshopFile } from "./house.ts";
import { at, digest, encode, expect, fingerprint, integer, json, list, object, string } from "./io.ts";

export const reportPin = "ab58b9acca03c0fbf22bfb886f910efa1497d19c22d42b3cd9fbaab39dd641d3";
export const mapPin = "e081f8d0b9b1c2d4624b5b5562374c5c34643342df9775bb7529ef8cabdf8f48";
const reportPath = "checks/next-integration/loader-check.json";
const mapPath = "checks/next-integration/integration-map.json";
const reportCounts = { animals: 5, island: 26, ride: 6, bodies: 14, characters: 17, outfits: 23, actions: 106, scenes: 78 };

export function townId(key: string) {
  const id = "town_workshop_" + key.toLowerCase().replace(/[^a-z0-9]+/g, "_");
  expect(/^town_workshop_[a-z0-9]+(?:_[a-z0-9]+)*$/.test(id), "Invalid Town asset identifier");
  return id;
}

export function verifyTownReportRow(row: Record<string, unknown>, bytes: Buffer) {
  const result = fingerprint(bytes);
  const key = string(row["key"], "source key");
  expect(row["ok"] === true && string(row["format"], "source format") && row["sha256"] === result.sha256 &&
    integer(row["bytes"], "source bytes", 1) === result.bytes, `Workshop loader evidence mismatch: ${key}`);
  const clips = list(row["sampled"], "verified clips").map((clip) => string(clip, "clip")).sort();
  const actual = inspectInput(bytes).tracks.map(({ name }) => name);
  expect(new Set(clips).size === clips.length && encode(clips).equals(encode(actual)), `Loader clip mismatch: ${key}`);
  return { clips, ...result };
}

function portableFile(group: string, name: string, reportFile: string) {
  switch (group) {
    case "animals": return `animals/output/models/${name}.glb`;
    case "island": return `expansion/output/models/${name}.glb`;
    case "ride": return `transport/output/${name.startsWith("veh_") ? "models" : "people"}/${name}.glb`;
    default: return reportFile;
  }
}

function runtimeKey(group: string, name: string) {
  if (group === "ride") return name.startsWith("veh_") ? `ride/${name}_interactive` : `ride/${name}_driver`;
  if (group === "island" && ["andres", "lucia", "marisol"].includes(name)) return `island/${name}_on_foot`;
  return `${group}/${name}`;
}

function workshopTree(root: string, directory = ""): string[] {
  return readdirSync(join(root, directory)).sort().flatMap((name) => {
    if (name.startsWith(".") || name === "node_modules" || name === "__pycache__") return [];
    const path = directory ? `${directory}/${name}` : name;
    const entry = lstatSync(join(root, path));
    expect(entry.isDirectory() || entry.isFile() || entry.isSymbolicLink(), `Unexpected workshop filesystem entry: ${path}`);
    return entry.isDirectory() ? workshopTree(root, path) : [path];
  });
}

export function exclusion(file: string) {
  if (/^assets\/bodies\/.*\.glb$/.test(file)) return "body-source-or-single-clip-export";
  if (/^transport\/output\/occupied\//.test(file)) return "occupied-ride-demo";
  if (/^transport\/output\/(?:checks|proof|tools|lib|licenses)\//.test(file)) return "ride-demo-support";
  if (/\.(?:html|jpe?g|png|mp4|webm|zip|gif|webp|wav|mp3)$/i.test(file)) return "preview-reference-or-distribution-copy";
  if (/^(?:animals|expansion|transport)\/(?!output\/)/.test(file)) return "workshop-master-or-intermediate";
  if (file.startsWith("checks/")) return "workshop-validation-evidence";
  return "workshop-authoring-or-reference";
}

export function scanTownSources(root: string) {
  const report = workshopFile(root, reportPath);
  const mapBytes = workshopFile(root, mapPath);
  expect(digest(report) === reportPin && digest(mapBytes) === mapPin, "Unrecognized Town loader report or integration map");
  const reportRows = parseReport(report);
  const counts = new Map<string, number>();
  const models = [];
  const motions = [];
  const sources = new Map<string, { file: string; provenance: string; destination: string; bytes: number; sha256: string }>();
  const sourceIds = new Set<string>();
  const destinations = new Map<string, string>();
  function register(file: string, provenance: string, destination: string, found = fingerprint(workshopFile(root, file))) {
    expect(!sources.has(file), `Duplicate workshop source: ${file}`);
    sources.set(file, { file, provenance, destination, bytes: found.bytes, sha256: found.sha256 });
  }
  for (const [key, row] of reportRows) {
    const parts = key.split("/");
    const [group, name] = parts;
    expect(group && name && parts.length === 2 && Object.hasOwn(reportCounts, group), "Unexpected loader source group");
    counts.set(group, (counts.get(group) ?? 0) + 1);
    const reportFile = string(row["src"], "report source");
    const evidence = verifyTownReportRow(row, workshopFile(root, reportFile));
    const id = townId(runtimeKey(group, name));
    expect(!sourceIds.has(id), `Duplicate workshop identifier: ${id}`);
    sourceIds.add(id);
    destinations.set(key, id);
    register(reportFile, "loader-report", id, evidence);
    if (group === "actions" || group === "scenes") {
      expect(evidence.clips.length === 1, "Expected one workshop reference clip");
      motions.push({ id, key, file: reportFile, clip: at(evidence.clips, 0, "Town reference clip") });
      continue;
    }
    const file = portableFile(group, name, reportFile);
    if (file !== reportFile) register(file, "portable-model", id);
    models.push({ id, file, key, clips: evidence.clips });
  }
  expect(Object.entries(reportCounts).every(([group, count]) => counts.get(group) === count), "Incomplete loader report");
  const map = object(json(mapBytes), "integration map");
  const npcs = Object.fromEntries(Object.entries(object(map["npcReferences"], "NPC references")).map(([role, value]) => {
    const id = destinations.get(string(value, "NPC source"));
    expect(id, `Missing workshop NPC model: ${role}`);
    return [role, id];
  }));
  expect(Object.keys(npcs).length === 26, "Incomplete workshop NPC map");
  const files = workshopTree(root);
  const extras = files.filter((file) => /^(?:assets\/(?:hair|gear|props)|transport\/output\/scenic)\/[\w.-]+\.glb$/.test(file));
  for (const [prefix, count] of [["assets/hair/", 10], ["assets/gear/", 14], ["assets/props/", 24], ["transport/output/scenic/", 11]] as const) {
    expect(extras.filter((file) => file.startsWith(prefix)).length === count, `Incomplete model inventory: ${prefix}`);
  }
  expect(files.filter((file) => /^assets\/bodies\/[\w.-]+\.glb$/.test(file)).length === 42, "Incomplete body source variants");
  expect(files.filter((file) => /^transport\/output\/occupied\/[\w.-]+\.glb$/.test(file)).length === 3,
    "Incomplete occupied ride reference inventory");
  for (const file of extras) {
    const key = file.replace(/^assets\/|^transport\/output\/|\.glb$/g, "");
    const id = townId(key);
    expect(!sourceIds.has(id), `Duplicate workshop identifier: ${id}`);
    sourceIds.add(id);
    const found = fingerprint(workshopFile(root, file));
    const same = file.startsWith("transport/output/scenic/") && [...sources.values()].find((row) =>
      row.provenance === "loader-report" && row.sha256 === found.sha256 && row.bytes === found.bytes);
    if (same) {
      register(file, "identical-scenic-copy", same.destination, found);
      continue;
    }
    register(file, "standalone-model", id, found);
    models.push({ id, key, file });
  }
  const configurations = [
    { name: "bike", key: "ride/veh_bicycle", parked: "veh_bicycle" },
    { name: "bus", key: "ride/veh_bus", parked: "veh_bus" },
    { name: "sedan", key: "ride/veh_car_sedan", parked: "veh_car_sedan" },
  ].map(({ name, key, parked }) => {
    const id = destinations.get(key);
    expect(id, "Missing interactive ride destination");
    const file = `transport/output/models/${name}.json`;
    register(file, "ride-configuration", id);
    return { name, file, id, parked };
  });
  register(reportPath, "pinned-verification", "loader-report");
  register(mapPath, "pinned-verification", "integration-map");
  for (const file of files) {
    if (sources.has(file)) continue;
    if (lstatSync(join(root, file)).isSymbolicLink()) {
      expect(file.startsWith("checks/"), "Unexpected symlink outside workshop checks");
      register(file, "excluded", "validation-symlink", fingerprint(Buffer.from(readlinkSync(join(root, file)))));
      continue;
    }
    const reason = exclusion(file);
    register(file, "excluded", reason);
  }
  return { sources, models, motions, npcs, configurations, reportRecords: reportRows.size };
}

export function publicSourceRows(sources: ReturnType<typeof scanTownSources>["sources"]) {
  return [...sources.values()].map(({ file, provenance, destination, bytes, sha256 }) => ({
    // Authoring filenames can contain dialogue or private labels. Identify all files without publishing paths.
    source: digest(Buffer.from(file)).slice(0, 24),
    group: file.includes("/") ? file.split("/")[0] : "workshop",
    provenance, destination, bytes, sha256,
  }));
}
