import { lstatSync, mkdtempSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { isAbsolute, join, relative, sep } from "node:path";
import { archiveFormat, compress } from "./archive.ts";
import type { Asset } from "./content.ts";
import { workshopFile } from "./house.ts";
import { encodeManifest, expect, fingerprint, json, read, repo, write } from "./io.ts";
import { identify, meshyNotice, spdx } from "./licenses.ts";
import { townPackId, townPackPinPath } from "./packs.ts";
import { TownBlobs } from "./town-catalog.ts";
import { collectTownModels, houseInputs, townFlags, townRideAnchors, townRideConfig } from "./town-models.ts";
import { collectTownMotion } from "./town-motion.ts";
import { mapPin, publicSourceRows, reportPin, scanTownSources } from "./town-sources.ts";

const notice = "coqui-next/assets/packs/town-workshop-notices/town-workshop.md";
const component = "town-workshop";
const catalogPath = "town-catalog.json";

export async function buildTownPack(workshop: string, models: string, originals: string, houseRoot: string, gltfpack: string,
  destination: string, generate: boolean) {
  expect(lstatSync(destination).isDirectory(), "Expected a private Town pack destination directory");
  const path = relative(workshop, destination);
  expect(isAbsolute(path) || path === ".." || path.startsWith(".." + sep), "Town destination must be outside the workshop");
  const scratch = mkdtempSync(join(destination, ".coqui-town-"));
  try {
    const input = scanTownSources(workshop);
    const house = houseInputs(houseRoot);
    const geometry = new TownBlobs("glb-slices");
    const tracks = new TownBlobs("track-samples");
    const modelsResult = await collectTownModels(workshop, models, originals, house, gltfpack, scratch, input.models, geometry);
    const { parked, buildSha256 } = modelsResult;
    const allModels = modelsResult.models;
    for (const { id, portableScenic } of allModels) {
      if (!portableScenic) continue;
      const file = `town-originals/${portableScenic.file}`;
      const { bytes, sha256 } = portableScenic.fingerprint;
      input.sources.set(file, { file, provenance: "scenic-portable-origin", destination: id, bytes, sha256 });
    }
    for (const source of input.sources.values()) {
      const id = allModels.find((asset) => asset.id === source.destination);
      if (id?.shared) source.destination = `${id.shared.pack}/${id.shared.id}`;
      if (source.provenance === "excluded" && source.destination === "body-source-or-single-clip-export") {
        // Some original walking exports were already registered in M16.
        const shared = allModels.find((model) => model.source.sha256 === source.sha256);
        if (shared) source.destination = shared.id;
      }
    }
    const motion = await collectTownMotion(workshop, input.motions, allModels, input.npcs,
      (id) => house.get(`motion/${id}.json`), tracks);
    const configs = input.configurations.map(({ name, id, file, parked: parkedId }) => {
      const model = allModels.find((entry) => entry.id === id);
      expect(model?.assembly && parked.some(({ id }) => id === parkedId), "Missing interactive or parked ride model");
      const anchors = townRideAnchors(name, model.namedNodes);
      const config = townRideConfig(name, json(workshopFile(workshop, file)));
      return { id, parkedId, anchors, config };
    });
    expect(allModels.some(({ key }) => key === "island/prop_pescado") &&
      allModels.some(({ key }) => key === "island/ani_fish"), "Live and plated fish must have distinct destinations");

    const measurements = {
      reportRecords: input.reportRecords, sourceFiles: input.sources.size, models: allModels.length,
      sharedModels: allModels.filter(({ shared }) => shared).length, motions: motion.motions.length, ...motion.counts,
      geometry: geometry.measurements(), tracks: tracks.measurements(),
    };
    const sourceEvidence = publicSourceRows(input.sources);
    const catalog = encodeManifest({
      schemaVersion: 1, id: townPackId, reportPin, mapPin, optimizer: { buildSha256, flags: townFlags },
      measurements, npcs: input.npcs, parked, rides: configs,
      models: allModels.map(({ portableScenic, ...model }) => {
        if (portableScenic) return { ...model, portableSource: portableScenic.fingerprint };
        return model;
      }), motions: motion.motions, sources: sourceEvidence,
    }, ["models", "motions", "sources"]);

    const entries: Asset[] = [
      ...geometry.assets(), ...tracks.assets(),
      { path: catalogPath, component, bytes: catalog },
      { path: "notices/town-workshop.md", component, bytes: read(repo, notice) },
      meshyNotice(),
    ];
    const license = spdx(entries.map(identify), {
      name: "Coqui optional Town Workshop", bundled: new Map(),
      components: [{ id: component, name: "Coquí workshop assets", license: "NOASSERTION",
        scope: "Workshop motion, custom data and mixed-origin media" }],
    });
    entries.push({ path: "licenses.spdx.json", component, bytes: encodeManifest(license, ["files", "relationships"]) });
    const { archive, compressedBytes, sha256 } = await compress(entries.map(({ path, bytes }) =>
      ({ path, size: bytes.length, data: bytes })), true);
    const filename = townPackId + ".tar.gz";
    const publicModels = allModels.map(({ id, source, shared, assembly, clips, wardrobe, triangles, textures }) => ({
      id, source: { bytes: source.bytes, sha256: source.sha256 }, clips: clips.length,
      ...(shared ? { shared } : { output: { bytes: assembly?.bytes, sha256: assembly?.sha256 }, triangles, textures }),
      ...(wardrobe ? { wardrobe } : {}),
    }));
    const manifest = encodeManifest({
      schemaVersion: 1, format: archiveFormat, id: townPackId, filename, compressedBytes, sha256,
      catalog: { path: catalogPath, ...fingerprint(catalog) }, reportPin, mapPin, optimizer: { buildSha256, flags: townFlags },
      measurements, npcs: input.npcs, parked, rides: configs.map(({ id, parkedId, anchors }) => ({ id, parkedId, anchors })),
      models: publicModels, sources: sourceEvidence,
    }, ["models", "sources"]);
    if (generate) write(repo, townPackPinPath, manifest);
    else expect(read(repo, townPackPinPath).equals(manifest), "Town workshop archive differs from public pins");
    for (const [path, bytes] of [[filename, archive], [catalogPath, catalog]] as const) {
      const staged = join(scratch, path);
      writeFileSync(staged, bytes, { flag: "wx", mode: 0o600 });
      renameSync(staged, join(destination, path));
    }
    return { id: townPackId, compressedBytes, sha256, catalogSha256: fingerprint(catalog).sha256, ...measurements };
  } finally {
    rmSync(scratch, { recursive: true, force: true });
  }
}
