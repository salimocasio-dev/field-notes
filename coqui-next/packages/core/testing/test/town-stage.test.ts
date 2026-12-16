import { expect, it } from "vitest";
import { FakeTownStageFactory, createFakeHost } from "@coqui/testing";
import { MOBILE_TOWN_STAGE_QUALITY, TOWN_STAGE_CONTRACT_VERSION } from "@coqui/contracts";
import type { TownStageCommand, TownStageEvent, TownStageOptions } from "@coqui/contracts";

const point = { x: 1, y: 2 };
const actor = { kind: "actor", id: "npc" } as const;
const item = { kind: "item", id: "object" } as const;
const doorway = { kind: "doorway", id: "entrance" } as const;
const options: TownStageOptions = {
  initial: {
    version: TOWN_STAGE_CONTRACT_VERSION,
    sceneId: "stage",
    buildingId: "house",
    roomId: null,
    timeBlock: "morning",
    actors: [{
      id: actor.id, kind: "npc", position: point, heading: 0, appearance: null, animation: "idle",
    }],
    items: [{ id: item.id, position: null, state: "normal" }],
    doorways: [{ id: doorway.id, highlighted: false, open: false }],
    camera: { mode: "overview" },
    reducedMotion: false,
  },
  viewport: { width: 400, height: 500, devicePixelRatio: 2 },
  quality: MOBILE_TOWN_STAGE_QUALITY,
  assets: () => { throw new Error("Headless stages must not resolve assets"); },
};

it("creates isolated headless stages, validates replacement and tracks viewport and active state", async () => {
  const mount = Symbol("no DOM");
  const factory = new FakeTownStageFactory<symbol>();
  const first = await factory.create(mount, options);
  const second = await factory.create(mount, options);
  expect(factory.creations).toEqual([{ mount, options, stage: first }, { mount, options, stage: second }]);

  const bad = { ...options.initial, sceneId: "" };
  await expect(factory.create(mount, { ...options, initial: bad })).rejects.toThrow("empty sceneId");
  expect(factory.creations).toHaveLength(2);
  expect(() => { first.apply(bad); }).toThrow("empty sceneId");
  expect(first.snapshot).toBe(options.initial);

  const next = { ...options.initial, sceneId: "next", actors: [], items: [], doorways: [] };
  first.apply(next);
  const viewport = { width: 300, height: 200, devicePixelRatio: 1 };
  first.resize(viewport);
  first.setActive(false);
  expect(first.snapshot).toEqual(next);
  expect(first.viewport).toEqual(viewport);
  expect(first.active).toBe(false);
  expect(second.snapshot).toBe(options.initial);
  expect(second.viewport).toEqual(options.viewport);
  expect(second.active).toBe(true);
});

it("emits stage lifecycle and tap events only on explicit calls and supports independent unsubscribe", async () => {
  const stage = await createFakeHost().townStageFactory.create(null, options);
  const events: TownStageEvent[] = [];
  const listener = (event: TownStageEvent) => { events.push(event); };
  const unsubscribe = stage.subscribe(listener);
  const duplicate = stage.subscribe(listener);
  duplicate();
  duplicate();
  const replaced = { ...options.initial, sceneId: "next" };
  stage.apply(replaced);

  expect(events).toEqual([]);
  stage.emitReady();
  stage.emitTap(item, point);
  stage.emitContextLost();
  stage.emitContextRestored();
  stage.emitError("assetLoadFailed", "fixture");
  expect(events).toEqual([
    { type: "ready", sceneId: "next" },
    { type: "tap", target: item, point },
    { type: "contextLost" },
    { type: "contextRestored" },
    { type: "error", code: "assetLoadFailed", detail: "fixture" },
  ]);

  unsubscribe();
  unsubscribe();
  stage.emitReady();
  expect(events).toHaveLength(5);
});

it("acknowledges every command synchronously with its request ID, including after disposal", async () => {
  const stage = await createFakeHost().townStageFactory.create({}, options);
  const events: TownStageEvent[] = [];
  const unsubscribe = stage.subscribe((event) => { events.push(event); });
  const testCases: readonly [TownStageCommand, TownStageEvent][] = [
    [{ type: "walkTo", actorId: actor.id, to: point, requestId: "walk" },
      { type: "completed", requestId: "walk" }],
    [{ type: "turnTo", actorId: actor.id, target: doorway, requestId: "turn" },
      { type: "completed", requestId: "turn" }],
    [{ type: "focusCamera", target: actor, requestId: "focus" },
      { type: "completed", requestId: "focus" }],
    [{ type: "playAnimation", actorId: actor.id, animation: "wave", requestId: "animate" },
      { type: "completed", requestId: "animate" }],
    [{ type: "pulse", target: item, requestId: "pulse-item" },
      { type: "completed", requestId: "pulse-item" }],
    [{ type: "pulse", target: { kind: "point", point }, requestId: "pulse-point" },
      { type: "completed", requestId: "pulse-point" }],
    [{ type: "walkTo", actorId: actor.id, to: { x: NaN, y: 2 }, requestId: "bad-point" },
      { type: "rejected", reason: "unreachable", requestId: "bad-point" }],
    [{ type: "focusCamera", target: { kind: "actor", id: "absent" }, requestId: "bad-target" },
      { type: "rejected", reason: "unknownTarget", requestId: "bad-target" }],
    [{ type: "focusCamera", target: { kind: "doorway", id: "absent" }, requestId: "bad-door" },
      { type: "rejected", reason: "unknownTarget", requestId: "bad-door" }],
    [{ type: "focusCamera", target: { kind: "point", point: { x: 0, y: Infinity } },
      requestId: "bad-focus" },
      { type: "rejected", reason: "unknownTarget", requestId: "bad-focus" }],
    [{ type: "playAnimation", actorId: "absent", animation: "wave", requestId: "bad-actor" },
      { type: "rejected", reason: "unknownActor", requestId: "bad-actor" }],
  ];
  for (const [index, [command, reply]] of testCases.entries()) {
    stage.send(command);
    expect(events).toHaveLength(index + 1);
    expect(events[index]).toEqual(reply);
  }
  expect(stage.commands).toEqual(testCases.map(([command]) => command));

  stage.canWalkTo = () => false;
  stage.send({ type: "walkTo", actorId: actor.id, to: point, requestId: "blocked" });
  expect(events.at(-1)).toEqual({ type: "rejected", reason: "unreachable", requestId: "blocked" });

  stage.apply({ ...options.initial, items: [] });
  const removed: TownStageCommand = { type: "pulse", target: item, requestId: "removed-item" };
  stage.send(removed);
  expect(events.at(-1)).toEqual({ type: "rejected", reason: "unknownTarget", requestId: "removed-item" });

  const count = events.length;
  stage.dispose();
  stage.dispose();
  expect(stage.active).toBe(false);
  expect(stage.disposed).toBe(true);
  stage.apply(options.initial);
  stage.resize({ width: 1, height: 1, devicePixelRatio: 1 });
  stage.setActive(true);
  stage.emitReady();
  stage.emitTap(item, point);
  stage.emitContextLost();
  stage.emitContextRestored();
  stage.emitError("sceneMissing", "fixture");
  expect(stage.snapshot.items).toEqual([]);
  expect(stage.viewport).toEqual(options.viewport);
  expect(stage.active).toBe(false);
  expect(events).toHaveLength(count);

  stage.send(removed);
  expect(stage.commands.at(-1)).toBe(removed);
  expect(events).toHaveLength(count + 1);
  expect(events.at(-1)).toEqual({ type: "rejected", reason: "disposed", requestId: "removed-item" });
  unsubscribe();
});
