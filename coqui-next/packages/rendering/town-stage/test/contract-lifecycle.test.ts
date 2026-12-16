// @vitest-environment jsdom
import {
  MOBILE_TOWN_STAGE_QUALITY,
  type TownStageEvent,
} from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import { createTownStageFactory } from '../src/index.ts';
import {
  createMockRendererHandle,
  DEFAULT_VIEWPORT,
  flushMicrotasks,
  makeTestSceneDescriptor,
  makeTestSnapshot,
} from './helpers.ts';

describe('ThreeTownStage contract lifecycle', () => {
  it('validates snapshots and emits ready on create() and scene switch apply()', async () => {
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });

    const mount = document.createElement('div');
    const invalidSnapshot = makeTestSnapshot({ sceneId: '' });
    await expect(
      factory.create(mount, {
        initial: invalidSnapshot,
        viewport: DEFAULT_VIEWPORT,
        quality: MOBILE_TOWN_STAGE_QUALITY,
        assets: (id) => `/models/${id}.glb`,
      }),
    ).rejects.toThrow(/empty sceneId/);

    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({ sceneId: 'test_living' }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => `/models/${id}.glb`,
    });

    const events: TownStageEvent[] = [];
    stage.subscribe((e) => {
      events.push(e);
    });
    await flushMicrotasks();

    expect(events).toContainEqual({ type: 'ready', sceneId: 'test_living' });
    expect(() => {
      stage.apply(makeTestSnapshot({ sceneId: '' }));
    }).toThrow(/empty sceneId/);

    stage.apply(makeTestSnapshot({ sceneId: 'test_kitchen' }));
    await flushMicrotasks();
    expect(events).toContainEqual({ type: 'ready', sceneId: 'test_kitchen' });

    stage.dispose();
  });

  it('guarantees one reply for all 5 commands and rejects unknownActor, unknownTarget, unreachable, and disposed', async () => {
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });

    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot(),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => `/models/${id}.glb`,
    });

    const events: TownStageEvent[] = [];
    stage.subscribe((e) => {
      events.push(e);
    });
    await flushMicrotasks();
    events.length = 0;

    // 1. turnTo, focusCamera, playAnimation, pulse -> completed
    stage.send({ type: 'turnTo', requestId: 'r1', actorId: 'player', target: { kind: 'item', id: 'sofa' } });
    stage.send({ type: 'focusCamera', requestId: 'r2', target: { kind: 'doorway', id: 'door_to_kitchen' } });
    stage.send({ type: 'playAnimation', requestId: 'r3', actorId: 'player', animation: 'wave' });
    stage.send({ type: 'pulse', requestId: 'r4', target: { kind: 'point', point: { x: 108, y: 281 } } });

    expect(events).toEqual([
      { type: 'completed', requestId: 'r1' },
      { type: 'completed', requestId: 'r2' },
      { type: 'completed', requestId: 'r3' },
      { type: 'completed', requestId: 'r4' },
    ]);

    events.length = 0;

    // 2. walkTo completes across stepped frames
    stage.send({ type: 'walkTo', requestId: 'walk-ok', actorId: 'player', to: { x: 120, y: 281 } });
    for (let ms = 16; ms <= 800; ms += 16) {
      stage.stepFrameForTest(ms);
    }
    expect(events.filter((e) => 'requestId' in e && e.requestId === 'walk-ok')).toEqual([
      { type: 'completed', requestId: 'walk-ok' },
    ]);

    // 3. Rejections: unknownActor, unknownTarget, unreachable
    events.length = 0;
    stage.send({ type: 'playAnimation', requestId: 'bad-actor', actorId: 'ghost', animation: 'talk' });
    stage.send({ type: 'focusCamera', requestId: 'bad-target', target: { kind: 'item', id: 'missing' } });
    stage.send({ type: 'turnTo', requestId: 'bad-point', actorId: 'player', target: { kind: 'point', point: { x: NaN, y: 0 } } });
    stage.send({ type: 'walkTo', requestId: 'bad-walk', actorId: 'player', to: { x: 108, y: 243 } }); // inside obstacle

    expect(events).toEqual([
      { type: 'rejected', requestId: 'bad-actor', reason: 'unknownActor' },
      { type: 'rejected', requestId: 'bad-target', reason: 'unknownTarget' },
      { type: 'rejected', requestId: 'bad-point', reason: 'unknownTarget' },
      { type: 'rejected', requestId: 'bad-walk', reason: 'unreachable' },
    ]);

    // 4. In-flight walkTo rejected with disposed on dispose(), and post-dispose commands rejected with disposed
    events.length = 0;
    stage.send({ type: 'walkTo', requestId: 'walk-inflight', actorId: 'player', to: { x: 60, y: 320 } });
    stage.dispose();
    stage.send({ type: 'pulse', requestId: 'after-dispose', target: { kind: 'actor', id: 'player' } });

    expect(events).toContainEqual({ type: 'rejected', requestId: 'walk-inflight', reason: 'disposed' });
    expect(events).toContainEqual({ type: 'rejected', requestId: 'after-dispose', reason: 'disposed' });
  });

  it('emits sceneMissing when sceneResolver returns null and webglUnavailable when WebGL2 is absent', async () => {
    const mock = createMockRendererHandle();
    const missingFactory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: () => null,
    });
    const mount1 = document.createElement('div');
    const missingStage = await missingFactory.create(mount1, {
      initial: makeTestSnapshot({ sceneId: 'unknown_room' }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });
    const missingEvents: TownStageEvent[] = [];
    missingStage.subscribe((e) => missingEvents.push(e));
    await flushMicrotasks();
    expect(missingEvents.some((e) => e.type === 'error' && e.code === 'sceneMissing')).toBe(true);
    missingStage.dispose();

    // No createRenderer in jsdom -> WebGL2 unavailable error emitted cleanly without crashing
    const noGlFactory = createTownStageFactory({
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });
    const mount2 = document.createElement('div');
    const noGlStage = await noGlFactory.create(mount2, {
      initial: makeTestSnapshot(),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });
    const noGlEvents: TownStageEvent[] = [];
    noGlStage.subscribe((e) => noGlEvents.push(e));
    await flushMicrotasks();
    expect(noGlEvents.some((e) => e.type === 'error' && e.code === 'webglUnavailable')).toBe(true);
    noGlStage.dispose();
  });

  it('handles setActive(false), resize(), and webglcontextlost / webglcontextrestored events', async () => {
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });
    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot(),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });

    const events: TownStageEvent[] = [];
    stage.subscribe((e) => {
      events.push(e);
    });
    await flushMicrotasks();

    stage.setActive(false);
    const rendersBeforeResize = mock.stats.renderCount;
    stage.resize({ width: 390, height: 844, devicePixelRatio: 3 });
    expect(stage.getStats().pixelRatio).toBe(1.5);
    expect(mock.stats.renderCount).toBe(rendersBeforeResize + 1);

    const canvas = mount.querySelector('canvas');
    expect(canvas).not.toBeNull();
    mock.stats.contextLost = true;
    canvas?.dispatchEvent(new Event('webglcontextlost', { cancelable: true }));
    expect(events).toContainEqual({ type: 'contextLost' });
    expect(stage.getStats().contextLostCount).toBe(1);

    mock.stats.contextLost = false;
    canvas?.dispatchEvent(new Event('webglcontextrestored'));
    expect(events).toContainEqual({ type: 'contextRestored' });

    stage.dispose();
  });
});
