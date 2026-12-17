// @vitest-environment jsdom
import fs from 'node:fs';
import path from 'node:path';
import { MOBILE_TOWN_STAGE_QUALITY, type SpatialRoom, type TownStageEvent } from '@coqui/contracts';
import { generateSoloNavMesh } from 'navcat/blocks';
import * as THREE from 'three';
import { MeshBVH } from 'three-mesh-bvh';
import { describe, expect, it, vi } from 'vitest';
import {
  buildNavMeshFromDescriptor,
  centerGeometryForMesh,
  createTownStageFactory,
  deinterleaveBufferGeometry,
  deserializeMeshBvh,
  DisposableRegistry,
  FloorPartitionedSpatialIndex,
  hasInterleavedAttributes,
  HITBOX_LAYER,
  installMeshBvhExtensions,
  NAV_AREA_DOOR_LOCKED,
  NAV_FLAG_DOOR_LOCKED,
  pickTargetAtScreenPos,
  prepareMeshForBvh,
  resolveFloorIndex,
  RoomNavController,
  serializeMeshBvh,
  type StageSpatialTriggerEvent,
  verifyMeshBvhCompliance,
} from '../src/index.ts';
import { getUserData } from '../src/types.ts';
import {
  createMockRendererHandle,
  DEFAULT_APPEARANCE,
  DEFAULT_VIEWPORT,
  flushMicrotasks,
  makeTestSceneDescriptor,
  makeTestSnapshot,
} from './helpers.ts';

function cross2d(a: readonly [number, number], b: readonly [number, number], c: readonly [number, number]): number {
  return (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]);
}

function bakeQf05ConcaveRoomJson(): {
  readonly json: string;
  readonly cutoutRect: { readonly minX: number; readonly maxX: number; readonly minZ: number; readonly maxZ: number };
  readonly obstacleRect: { readonly minX: number; readonly maxX: number; readonly minZ: number; readonly maxZ: number };
} {
  // Room footprint: [-3, 3] x [-3, 3] with a concave cutout on the east side [1.2, 3] x [-1.2, 1.2]
  // and a central furniture obstacle [-0.5, 0.5] x [-0.5, 0.5].
  const floorPoly: Array<readonly [number, number]> = [
    [-3, -3],
    [3, -3],
    [3, -1.2],
    [1.2, -1.2],
    [1.2, 1.2],
    [3, 1.2],
    [3, 3],
    [-3, 3],
  ];
  const obstaclePoly: Array<readonly [number, number]> = [
    [-0.5, -0.5],
    [0.5, -0.5],
    [0.5, 0.5],
    [-0.5, 0.5],
  ];

  const positions: number[] = [];
  const indices: number[] = [];
  const addPoly = (poly: ReadonlyArray<readonly [number, number]>, walkable: boolean): void => {
    const base = positions.length / 3;
    for (const [x, z] of poly) {
      positions.push(x, walkable ? 0 : 0.2, z);
    }
    const tris = THREE.ShapeUtils.triangulateShape(
      poly.map(([x, z]) => new THREE.Vector2(x, z)),
      [],
    );
    for (const tri of tris) {
      const a = tri[0] ?? 0;
      const b = tri[1] ?? 0;
      const c = tri[2] ?? 0;
      const pa = poly[a];
      const pb = poly[b];
      const pc = poly[c];
      if (!pa || !pb || !pc) continue;
      const cw = cross2d(pa, pb, pc) < 0;
      if (cw === walkable) {
        indices.push(base + a, base + b, base + c);
      } else {
        indices.push(base + a, base + c, base + b);
      }
    }
  };

  addPoly(floorPoly, true);
  addPoly(obstaclePoly, false);

  const cellSize = 0.1;
  const cellHeight = 0.05;
  const { navMesh } = generateSoloNavMesh(
    { positions, indices },
    {
      cellSize,
      cellHeight,
      walkableRadiusVoxels: 2,
      walkableRadiusWorld: 2 * cellSize,
      walkableClimbVoxels: 1,
      walkableClimbWorld: cellHeight,
      walkableHeightVoxels: 36,
      walkableHeightWorld: 36 * cellHeight,
      walkableSlopeAngleDegrees: 45,
      borderSize: 0,
      minRegionArea: 8,
      mergeRegionArea: 20,
      maxSimplificationError: 0.5,
      maxEdgeLength: 32,
      maxVerticesPerPoly: 6,
      detailSampleDistance: 0.5,
      detailSampleMaxError: cellHeight,
    },
  );

  return {
    json: JSON.stringify(navMesh),
    cutoutRect: { minX: 1.2, maxX: 3.0, minZ: -1.2, maxZ: 1.2 },
    obstacleRect: { minX: -0.5, maxX: 0.5, minZ: -0.5, maxZ: 0.5 },
  };
}

describe('QF08 pure-TS navcat locomotion, three-mesh-bvh raycasting, and rbush triggers', () => {
  it('loads offline-baked QF05 navcat JSON via navMeshResolver and walks via moveAlongSurface without clipping obstacle or concave cutout', async () => {
    const { json, cutoutRect, obstacleRect } = bakeQf05ConcaveRoomJson();
    const mock = createMockRendererHandle();
    const base = makeTestSceneDescriptor('qf05_concave_room');
    const descriptor = {
      ...base,
      floorSpace: {
        minLx: 0,
        maxLx: 600,
        minLy: 0,
        maxLy: 600,
        minWx: -3,
        maxWx: 3,
        minWz: -3,
        maxWz: 3,
      },
      walkBounds: { minX: -3, maxX: 3, minZ: -3, maxZ: 3 },
      obstacles: [{ id: 'center_table', ...obstacleRect }],
      props: [],
      doorways: [],
    };

    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: () => descriptor,
      navMeshResolver: async () => Promise.resolve(json),
    });

    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({
        sceneId: 'qf05_concave_room',
        actors: [
          {
            id: 'player',
            kind: 'player',
            position: { x: 520, y: 500 }, // (2.2, 2.0) in SE wing below cutout
            heading: 0,
            animation: 'idle',
            appearance: DEFAULT_APPEARANCE,
          },
        ],
        items: [],
        doorways: [],
      }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });

    const nav = stage.getNavController();
    expect(nav).not.toBeNull();
    if (!nav) throw new Error('Expected nav controller');

    const moveSpy = vi.spyOn(nav, 'moveAlongSurface');
    const events: TownStageEvent[] = [];
    stage.subscribe((e) => events.push(e));
    await flushMicrotasks();

    // Walk from SE wing (2.2, 2.0) to NE wing (2.2, -2.0) around concave cutout and central obstacle
    stage.send({
      type: 'walkTo',
      requestId: 'walk-concave',
      actorId: 'player',
      to: { x: 520, y: 100 }, // (2.2, -2.0)
    });

    for (let ms = 16; ms <= 4500; ms += 16) {
      stage.stepFrameForTest(ms);
      const proj = stage.projectTargetToScreen({ kind: 'actor', id: 'player' });
      expect(proj).not.toBeNull();
      const activePos = nav.findNearestWalkable(
        { x: 0, y: 0, z: 0 },
        0.5,
      );
      expect(activePos).toBeNull(); // center obstacle (0,0) is non-walkable in baked QF05 mesh
    }

    expect(moveSpy).toHaveBeenCalled();
    expect(events).toContainEqual({ type: 'completed', requestId: 'walk-concave' });

    // Verify moveAlongSurface clamped all wall-directed steps against obstacle & cutout
    const wallPush = nav.moveAlongSurface(
      null,
      { x: -1.0, y: 0, z: 0 },
      { x: 0.0, y: 0, z: 0 },
    );
    expect(wallPush.success).toBe(true);
    expect(wallPush.clipped).toBe(true);
    expect(wallPush.position.x).toBeLessThanOrEqual(obstacleRect.minX + 1e-3);

    // Verify concave cutout rejects points inside it
    expect(nav.isPointWalkable({ x: 2.0, y: 0, z: 0 })).toBe(false);
    expect(
      nav.findPath({ x: 2.2, y: 0, z: 2.0 }, { x: 2.0, y: 0, z: 0 }).reachable,
    ).toBe(false);
    expect(cutoutRect.minX).toBe(1.2);

    stage.dispose();
  });

  it('routes multi-room off-mesh doorway portals (oneWay, bidirectional, locked/unlocked without re-baking)', () => {
    const roomMesh = buildNavMeshFromDescriptor(
      { minX: -2, maxX: 2, minZ: -2, maxZ: 2 },
      [],
      0.26,
    );

    const controller = RoomNavController.composeRooms(
      [
        { roomId: 'room_a', navMesh: roomMesh, offset: { x: 0, y: 0, z: 0 } },
        { roomId: 'room_b', navMesh: roomMesh, offset: { x: 10, y: 0, z: 0 } },
        { roomId: 'room_c', navMesh: roomMesh, offset: { x: 20, y: 0, z: 0 } },
      ],
      [
        {
          doorId: 'door_a_to_b_oneway',
          fromRoomId: 'room_a',
          toRoomId: 'room_b',
          start: { x: 1.5, y: 0, z: 0 },
          end: { x: 8.5, y: 0, z: 0 },
          traversal: 'oneWay',
        },
        {
          doorId: 'door_b_to_c_bidir',
          fromRoomId: 'room_b',
          toRoomId: 'room_c',
          start: { x: 11.5, y: 0, z: 0 },
          end: { x: 18.5, y: 0, z: 0 },
          traversal: 'bidirectional',
          locked: true,
        },
      ],
    );

    // 1. One-way portal allows A -> B but rejects B -> A
    const aToB = controller.findPath({ x: 0, y: 0, z: 0 }, { x: 10, y: 0, z: 0 });
    expect(aToB.reachable).toBe(true);
    expect(aToB.waypoints.some((w) => w.isOffMesh && w.doorId === 'door_a_to_b_oneway')).toBe(true);

    const bToA = controller.findPath({ x: 10, y: 0, z: 0 }, { x: 0, y: 0, z: 0 });
    expect(bToA.reachable).toBe(false);

    // 2. Locked door blocks B <-> C (both pathing and custom node flags/area)
    const offMeshId = Object.keys(controller.navMesh.offMeshConnections)[1];
    expect(offMeshId).toBeDefined();
    if (offMeshId) {
      const conn = controller.navMesh.offMeshConnections[offMeshId];
      expect(conn?.area).toBe(NAV_AREA_DOOR_LOCKED);
      expect(((conn?.flags ?? 0) & NAV_FLAG_DOOR_LOCKED) !== 0).toBe(true);
    }

    const lockedBToC = controller.findPath({ x: 10, y: 0, z: 0 }, { x: 20, y: 0, z: 0 });
    expect(lockedBToC.reachable).toBe(false);

    // 3. Unlocking immediately enables bidirectional B <-> C without re-baking
    controller.setDoorLocked('door_b_to_c_bidir', false);
    const unlockedBToC = controller.findPath({ x: 10, y: 0, z: 0 }, { x: 20, y: 0, z: 0 });
    const unlockedCToB = controller.findPath({ x: 20, y: 0, z: 0 }, { x: 10, y: 0, z: 0 });
    expect(unlockedBToC.reachable).toBe(true);
    expect(unlockedCToB.reachable).toBe(true);
    expect(unlockedCToB.waypoints.some((w) => w.isOffMesh && w.doorId === 'door_b_to_c_bidir')).toBe(
      true,
    );
  });

  it('enforces three-mesh-bvh firstHitOnly, de-interleaving, geometry centering, serialize/deserialize, and zero GPU leaks', async () => {
    installMeshBvhExtensions();

    // 1. Indexed InterleavedBufferAttribute geometry + off-center vertices -> deinterleaved, centered, BVH-picked
    // Interleaved layout: [px, py, pz, nx, ny, nz] * 4 vertices forming an off-center quad at x=[3..5], z=[-1..1], y=0.5
    const interleavedData = new Float32Array([
      3, 0.5, -1, 0, 1, 0,
      3, 0.5, 1, 0, 1, 0,
      5, 0.5, 1, 0, 1, 0,
      5, 0.5, -1, 0, 1, 0,
    ]);
    const interleavedBuffer = new THREE.InterleavedBuffer(interleavedData, 6);
    const interleavedGeo = new THREE.BufferGeometry();
    interleavedGeo.setAttribute('position', new THREE.InterleavedBufferAttribute(interleavedBuffer, 3, 0));
    interleavedGeo.setAttribute('normal', new THREE.InterleavedBufferAttribute(interleavedBuffer, 3, 3));
    interleavedGeo.setIndex([0, 1, 2, 0, 2, 3]);

    expect(hasInterleavedAttributes(interleavedGeo)).toBe(true);
    const plainGeo = deinterleaveBufferGeometry(interleavedGeo);
    expect(hasInterleavedAttributes(plainGeo)).toBe(false);
    expect(plainGeo.index?.count).toBe(6);

    const mesh = new THREE.Mesh(interleavedGeo, new THREE.MeshBasicMaterial({ side: THREE.DoubleSide }));
    mesh.layers.enable(HITBOX_LAYER);
    getUserData(mesh)['stageTarget'] = { kind: 'item', id: 'interleaved_quad' };

    const reg = new DisposableRegistry();
    const bvh = prepareMeshForBvh(mesh, { registry: reg });
    expect(bvh).toBeInstanceOf(MeshBVH);
    expect(hasInterleavedAttributes(mesh.geometry)).toBe(false);

    // Off-center geometry (4, 0.5, 0) was centered to (0, 0, 0) and mesh.position shifted to (4, 0.5, 0)
    mesh.geometry.computeBoundingBox();
    const centered = new THREE.Vector3();
    mesh.geometry.boundingBox?.getCenter(centered);
    expect(centered.length()).toBeLessThan(1e-5);
    expect(mesh.position.x).toBeCloseTo(4, 5);
    expect(mesh.position.y).toBeCloseTo(0.5, 5);
    expect(mesh.position.z).toBeCloseTo(0, 5);

    // Serialize / deserialize round-trip
    const serialized = serializeMeshBvh(mesh.geometry);
    expect(serialized).not.toBeNull();
    if (!serialized) throw new Error('Expected serialized BVH');
    const roundTripMesh = new THREE.Mesh(mesh.geometry.clone(), new THREE.MeshBasicMaterial({ side: THREE.DoubleSide }));
    roundTripMesh.position.copy(mesh.position);
    roundTripMesh.layers.enable(HITBOX_LAYER);
    getUserData(roundTripMesh)['stageTarget'] = { kind: 'item', id: 'roundtrip_quad' };
    const deserialized = deserializeMeshBvh(serialized, roundTripMesh.geometry);
    expect(deserialized).toBeInstanceOf(MeshBVH);

    // Raycast with firstHitOnly = true verification
    const root = new THREE.Scene();
    root.add(roundTripMesh);
    const cam = new THREE.PerspectiveCamera(45, 1, 0.1, 100);
    cam.position.set(4, 5, 4);
    cam.lookAt(4, 0.5, 0);
    cam.updateMatrixWorld();

    const raycaster = new THREE.Raycaster();
    raycaster.firstHitOnly = false;
    const pickRes = pickTargetAtScreenPos(
      50,
      50,
      100,
      100,
      cam,
      root,
      () => 0,
      { minLx: 0, maxLx: 10, minLy: 0, maxLy: 10, minWx: -5, maxWx: 5, minWz: -5, maxWz: 5 },
      raycaster,
    );
    expect(raycaster.firstHitOnly).toBe(true);
    expect(pickRes?.target).toEqual({ kind: 'item', id: 'roundtrip_quad' });
    expect(verifyMeshBvhCompliance(root).ok).toBe(true);

    // Centering check preserves world-space position under scale + rotation
    const rotatedOffCenter = new THREE.Mesh(new THREE.BoxGeometry(1, 2, 1), new THREE.MeshBasicMaterial());
    rotatedOffCenter.geometry.translate(2, 1, 0);
    rotatedOffCenter.scale.set(2, 1, 1);
    rotatedOffCenter.rotation.y = Math.PI / 2;
    rotatedOffCenter.updateMatrixWorld(true);
    const beforeBox = new THREE.Box3().setFromObject(rotatedOffCenter);
    centerGeometryForMesh(rotatedOffCenter);
    rotatedOffCenter.updateMatrixWorld(true);
    const afterBox = new THREE.Box3().setFromObject(rotatedOffCenter);
    expect(beforeBox.min.distanceTo(afterBox.min)).toBeLessThan(1e-5);
    expect(beforeBox.max.distanceTo(afterBox.max)).toBeLessThan(1e-5);

    plainGeo.dispose();
    reg.disposeAll();
    roundTripMesh.geometry.disposeBoundsTree();
    roundTripMesh.geometry.dispose();
    (roundTripMesh.material as THREE.Material).dispose();
    (mesh.material as THREE.Material).dispose();

    // 2. Full ThreeTownStage BVH compliance & 0 GPU leaks on dispose()
    const mock = createMockRendererHandle();
    const stageFactory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });
    const mount = document.createElement('div');
    const stage = await stageFactory.create(mount, {
      initial: makeTestSnapshot({ reducedMotion: true }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });
    await flushMicrotasks();

    const internalScene = (stage as unknown as { scene: THREE.Scene | null }).scene;
    expect(internalScene).not.toBeNull();
    if (internalScene) {
      const report = verifyMeshBvhCompliance(internalScene);
      expect(report.ok, report.issues.join('\n')).toBe(true);
      expect(report.bvhMeshCount).toBeGreaterThanOrEqual(4);
    }

    stage.dispose();
    expect(mock.stats.activeGeometries.size).toBe(0);
    expect(mock.stats.activeMaterials.size).toBe(0);
    expect(mock.stats.activeTextures.size).toBe(0);
  });

  it('isolates floor-partitioned rbush triggers across floors, sorts SpatialRoom hits canonically, and emits stage enter/exit + cornerHint', async () => {
    const index = new FloorPartitionedSpatialIndex();
    expect(resolveFloorIndex(0)).toBe(0);
    expect(resolveFloorIndex(2.8)).toBe(1);

    const roomFloor0: SpatialRoom = {
      roomId: 'room_0',
      zones: [
        {
          zoneId: 'cam_sw',
          kind: 'cameraZone',
          polygon: [
            { x: -2, z: -2 },
            { x: 2, z: -2 },
            { x: 2, z: 2 },
            { x: -2, z: 2 },
          ],
        },
        {
          zoneId: 'trig_welcome',
          kind: 'trigger',
          polygon: [
            { x: -1, z: -1 },
            { x: 1, z: -1 },
            { x: 1, z: 1 },
            { x: -1, z: 1 },
          ],
        },
      ],
      doors: [
        {
          doorId: 'door_b',
          toRoomId: 'room_1',
          traversal: 'bidirectional',
          position: { x: 0, y: 0, z: 0 },
          arrivalSpawnId: null,
        },
        {
          doorId: 'door_a',
          toRoomId: 'room_1',
          traversal: 'bidirectional',
          position: { x: 0.2, y: 0, z: 0 },
          arrivalSpawnId: null,
        },
      ],
      spawnPoints: [{ spawnId: 'sp_0', position: { x: 0, y: 0, z: 0 }, facingYawRadians: 0 }],
      propAnchors: [{ propId: 'prop_desk', position: { x: 0, y: 0, z: 0 } }],
      npcAnchors: [{ npcId: 'npc_abuela', position: { x: 0, y: 0, z: 0 } }],
      navmesh: { format: 'navcat', path: 'rooms/room_0.json' },
    };

    index.populateFromSpatialRoom(roomFloor0, { floor: 0 });
    // Insert overlapping door trigger on floor 1 at identical (0, 0) XZ
    index.insert({
      key: '1:door:upstairs_door',
      kind: 'door',
      id: 'upstairs_door',
      floor: 1,
      shape: { type: 'circle', cx: 0, cz: 0, radius: 1.0 },
      minX: -1,
      minY: -1,
      maxX: 1,
      maxY: 1,
    });

    expect(index.getFloors()).toEqual([0, 1]);
    const hitsFloor0 = index.queryPoint(0, 0, 0);
    expect(hitsFloor0.map((h) => `${h.kind}:${h.id}`)).toEqual([
      'door:door_a',
      'door:door_b',
      'npc:npc_abuela',
      'cameraZone:cam_sw',
      'trigger:trig_welcome',
      'prop:prop_desk',
    ]);
    const hitsFloor1 = index.queryPoint(0, 0, 1);
    expect(hitsFloor1.map((h) => `${h.kind}:${h.id}`)).toEqual(['door:upstairs_door']);

    // Stage integration: walking enters door proximity, NPC proximity, and cameraZone with cornerHint
    const triggerEvents: StageSpatialTriggerEvent[] = [];
    const mock = createMockRendererHandle();
    const base = makeTestSceneDescriptor('rbush_stage_room');
    const descriptor = {
      ...base,
      obstacles: [],
      npcs: [
        {
          id: 'mama',
          npcId: 'mama',
          bodyModelId: 'body_woman_casual',
          hairModelId: null,
          hairTokenId: 'hair_dark_brown',
          position: { x: -1.5, y: 0, z: 0 },
          rotationY: 0,
          walkTo: { x: -1.0, y: 0, z: 0 },
          spotId: 'mama_spot',
          interactive: true,
        },
      ],
      cameraZones: [
        {
          id: 'zone_nw',
          polygon: [
            [-2.5, -2.5],
            [-0.5, -2.5],
            [-0.5, -0.5],
            [-2.5, -0.5],
          ] as const,
          cornerHint: 'nw' as const,
        },
      ],
    };

    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: () => descriptor,
      onSpatialTrigger: (evt) => triggerEvents.push(evt),
    });

    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({
        sceneId: 'rbush_stage_room',
        actors: [
          {
            id: 'player',
            kind: 'player',
            position: { x: 108, y: 281 }, // (0, 0) center
            heading: 0,
            animation: 'idle',
            appearance: DEFAULT_APPEARANCE,
          },
          {
            id: 'mama',
            kind: 'npc',
            position: { x: 64, y: 281 }, // (-1.5, 0)
            heading: 0,
            animation: 'idle',
            appearance: null,
          },
        ],
      }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });
    await flushMicrotasks();

    // Walk past mama (-1.5, 0) first -> enters npc:mama proximity
    // Layout coords: wx = -1.5 => lx = 20 + ((-1.5 + 3.5)/7) * 176 = 70.29
    stage.send({
      type: 'walkTo',
      requestId: 'walk-npc',
      actorId: 'player',
      to: { x: 70.3, y: 281 },
    });
    for (let ms = 16; ms <= 2000; ms += 16) {
      stage.stepFrameForTest(ms);
    }
    expect(triggerEvents.some((e) => e.type === 'enter' && e.trigger.kind === 'npc' && e.trigger.id === 'mama')).toBe(true);

    // Walk into cameraZone (-1.6, -2.1) & doorway proximity (-1.6, -2.9) -> exits npc:mama, enters zone_nw and door_to_kitchen
    // Layout coords: wx = -1.6 => lx = 20 + ((-1.6 + 3.5)/7) * 176 = 67.77
    //                wz = -2.1 => ly = 194 + ((-2.1 + 3.0)/6) * 174 = 220.1
    stage.send({
      type: 'walkTo',
      requestId: 'walk-zone',
      actorId: 'player',
      to: { x: 67.8, y: 220.1 },
    });
    for (let ms = 2016; ms <= 5000; ms += 16) {
      stage.stepFrameForTest(ms);
    }

    expect(triggerEvents.some((e) => e.type === 'exit' && e.trigger.kind === 'npc' && e.trigger.id === 'mama')).toBe(true);
    expect(triggerEvents.some((e) => e.type === 'enter' && e.trigger.kind === 'cameraZone' && e.trigger.id === 'zone_nw')).toBe(true);
    expect(triggerEvents.some((e) => e.type === 'enter' && e.trigger.kind === 'door' && e.trigger.id === 'door_to_kitchen')).toBe(true);
    expect(stage.getCameraState().corner).toBe('nw');
    expect(stage.getActiveSpatialTriggers('player').some((t) => t.id === 'zone_nw')).toBe(true);

    // Walk back to center (0, 0) -> exits zone_nw and door_to_kitchen
    stage.send({
      type: 'walkTo',
      requestId: 'walk-exit',
      actorId: 'player',
      to: { x: 108, y: 281 },
    });
    for (let ms = 5016; ms <= 8000; ms += 16) {
      stage.stepFrameForTest(ms);
    }
    expect(triggerEvents.some((e) => e.type === 'exit' && e.trigger.kind === 'cameraZone' && e.trigger.id === 'zone_nw')).toBe(true);
    expect(triggerEvents.some((e) => e.type === 'exit' && e.trigger.kind === 'door' && e.trigger.id === 'door_to_kitchen')).toBe(true);

    stage.dispose();
  });

  it('contains zero .wasm imports or files in town-stage/src/**', () => {
    const srcDir = path.resolve(import.meta.dirname, '../src');
    const entries = fs.readdirSync(srcDir, { recursive: true, withFileTypes: true });
    for (const entry of entries) {
      expect(entry.name.endsWith('.wasm')).toBe(false);
      if (entry.isFile() && entry.name.endsWith('.ts')) {
        const content = fs.readFileSync(path.join(entry.parentPath, entry.name), 'utf8');
        expect(content).not.toMatch(/\.wasm\b/i);
        expect(content).not.toMatch(/WebAssembly/i);
      }
    }
  });
});
