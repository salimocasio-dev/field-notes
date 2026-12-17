import { createServer } from "vite";
import type { ViteDevServer } from "vite";
import { join } from "node:path";
import type * as ContentModule from "@coqui/content";
import type * as OverlayModule from "@coqui/town-overlays";
import type * as SceneModule from "@coqui/town-scenes";
import type * as WorldModule from "@coqui/world";
import { expect, isMissing, read, repo } from "./io.ts";
import { extendedModels, models, rooms, sceneRooms } from "./profile.ts";

// Canonical quest inputs for dynamic targets. The app's hit testing and target
// mapping are verified in the installed build, separately from this reducer run.
const scriptedTargets: Readonly<Record<string, readonly string[]>> = {
  family_house_front: [
    "porch_shutters", "porch_table_water", "porch_table_juice", "porch_side_table",
    "plant_big_planter", "plant_small_pot_1", "plant_small_pot_2", "plant_window_box",
    "porch_chair_empty_glass", "porch_chair_kid", "porch_chair_mama", "porch_chair_1", "porch_chair_2", "porch_umbrella",
  ],
  family_house_living: ["living_empty_glass", "living_table", "living_chair", "living_sofa"],
  family_house_kitchen: ["kitchen_guineo"],
  family_house_patio: ["patio_flowers", "patio_ball_big", "patio_ball_small"],
  family_house_bathroom: ["bathroom_sink"],
  family_house_bedroom: ["bedroom_bed"],
};

export async function withLoader<T>(action: (load: ViteDevServer["ssrLoadModule"]) => Promise<T>) {
  const nodeEnv = process.env["NODE_ENV"];
  const vite = await createServer({
    root: join(repo, "coqui-next"), configFile: false,
    server: { middlewareMode: true, watch: null, ws: false },
  });
  try {
    return await action(vite.ssrLoadModule.bind(vite));
  } finally {
    if (nodeEnv === undefined) delete process.env["NODE_ENV"];
    else process.env["NODE_ENV"] = nodeEnv;
    await vite.close();
  }
}

export async function checkSceneParity(): Promise<void> {
  await withLoader(async (load) => {
    const scenes = await load("@coqui/town-scenes") as typeof SceneModule;
    expect(Object.keys(scenes.SCENE_MODEL_INVENTORY).length === Object.keys(sceneRooms).length, "Active Town room count changed");
    for (const [id, placements] of Object.entries(sceneRooms)) {
      const expected = scenes.SCENE_MODEL_INVENTORY[id];
      expect(expected && Object.keys(expected).length === Object.keys(placements).length &&
        Object.entries(placements).every(([model, count]) => expected[model] === count), `Stale scene placement inventory: ${id}`);
    }
    for (const [catalog, configured] of [[scenes.STARTER_MODEL_CATALOG, models], [scenes.EXTENDED_MODEL_CATALOG, extendedModels]] as const) {
      expect(Object.keys(catalog).length === configured.length && configured.every(({ id }) => Object.hasOwn(catalog, id)),
        "Town model catalogs disagree with the asset pipeline profile");
    }
  });
}

export async function verifyOfflineLoop(root: string) {
  return withLoader(async (load) => {
    const content = await load("@coqui/content") as typeof ContentModule;
    const scenes = await load("@coqui/town-scenes") as typeof SceneModule;
    const overlays = await load("@coqui/town-overlays") as typeof OverlayModule;
    const world = await load("@coqui/world") as typeof WorldModule;
    const pack = overlays.prepareActiveTownPack(await new content.TownPackLoader(
      (path) => Promise.resolve(read(root, path).toString("utf8"))).load("es"));
    const availableRecordings = new Set<string>();
    for (const id of pack.recordedClipIds) {
      const clip = pack.audioManifest[id];
      expect(clip, `Recorded Town clip missing from the catalog: ${id}`);
      try {
        if (read(root, clip.assetPath).length > 0) availableRecordings.add(id);
      } catch (error) {
        if (!isMissing(error)) throw error;
      }
    }
    expect(pack.houseTurns, "Assembled Day-1 pack has no speaking turns");
    const scriptedPropIds = Object.fromEntries(rooms.map(({ id }) => {
      const layout = pack.rooms[id];
      expect(layout, `Missing offline room: ${id}`);
      const scene = scenes.convertTownRoom(layout);
      const placements = sceneRooms[id];
      expect(placements, `Missing offline scene placement inventory: ${id}`);
      for (const model of Object.keys(placements)) read(root, `models/${model}.glb`);
      return [id, new Set([...scene.props.map(({ id }) => id), ...scriptedTargets[id] ?? []])];
    }));
    const journeys = [];
    for (const gender of ["boy", "girl"] as const) {
      const report = world.validateFamilyHouseGraph({
        pack, scriptedPropIds, availableRecordings, houseTurns: pack.houseTurns, gender,
        speechEnabled: false, canSpeak: () => false, mouthAttempts: () => 0,
      });
      expect(report.ok && report.reachable.includes("q15Done"),
        `Offline Day-1 traversal failed for ${gender}: ${JSON.stringify(report)}`);
      const visited = new Set<string>(report.reachable.map((step) => world.FAMILY_HOUSE_GRAPH[step].room));
      expect(visited.size === rooms.length && rooms.every(({ id }) => visited.has(id)),
        "The offline traversal did not visit all six rooms");
      journeys.push({ gender, rooms: visited.size, steps: report.reachable.length, states: report.executableStateCount });
    }
    return journeys;
  });
}
