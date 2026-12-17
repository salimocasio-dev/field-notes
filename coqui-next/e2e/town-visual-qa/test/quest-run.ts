import assert from 'node:assert/strict';
import { readFile, writeFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { playQuest, type QuestQaCheckpoint } from '@coqui/testing';
import type { Browser, Page } from 'playwright';
import { FRAME_QUANTUM_MS, openPage, QUEST_EPOCH, QUEST_VIEWPORT, send, snapshot, stepFrames, waitQuestReady } from './browser.ts';
import { RESOURCE_ROOMS, RESOURCE_SWAP_COUNT } from './cases.ts';
import { loadFixture, requireValue } from './fixture.ts';
import { createVisualQuest, QUEST_ID, QUEST_ROOM } from './quest-fixture.ts';
import type { QuestControl } from './quest-host.ts';
import { writeContactSheet } from './visual.ts';

type Api = NonNullable<Window['__GAME_QA__']>;
type NoArguments = Exclude<keyof Api, 'teleport' | 'auditRaycastHitbox'>;
const PANELS = ['Arrival', 'Objective + beacon', 'Navmesh + hitboxes', 'Dialogue + glossary'] as const;
const SLUGS = ['arrival', 'objective', 'overhead', 'dialogue'] as const;

function read<K extends NoArguments>(page: Page, method: K): Promise<ReturnType<Api[K]>> {
  return page.evaluate((name) => {
    if (!window.__GAME_QA__) throw new Error('Missing quest QA API');
    return window.__GAME_QA__[name]() as ReturnType<Api[K]>;
  }, method);
}

async function restore(page: Page, serialized: string) {
  return page.evaluate((json) => {
    if (!window.__GAME_QA__) throw new Error('Missing quest QA API');
    return window.__GAME_QA__.teleport(json);
  }, serialized);
}

function rays(page: Page, id: string) {
  return page.evaluate((entityId) => window.__GAME_QA__?.auditRaycastHitbox(entityId), id);
}

function control(page: Page, command: QuestControl) {
  return send(page, { kind: 'quest', command });
}

async function captureFrame(page: Page) {
  await control(page, { kind: 'frame' });
  await stepFrames(page, 2);
  return read(page, 'auditRenderHealth');
}

function pngSize(png: Buffer) {
  assert(png.subarray(0, 8).equals(Buffer.from('89504e470d0a1a0a', 'hex')));
  return { width: png.readUInt32BE(16), height: png.readUInt32BE(20) };
}

async function resources(page: Page, errors: readonly string[]) {
  const ready = [];
  for (let i = 0; i < RESOURCE_SWAP_COUNT + 2; i += 1) {
    // Include warm baselines for both rooms. End in the kitchen for capture.
    const id = RESOURCE_ROOMS[i % 2];
    assert(id);
    const before = await snapshot(page);
    await send(page, { kind: 'room', id });
    ready.push(await waitQuestReady(page, id, before.frames, errors));
    await control(page, { kind: 'sample' });
  }
  const health = await captureFrame(page);
  assert(health.ok, JSON.stringify(health));
  return { ready, health };
}

async function negativeControls(page: Page, checkpoint: QuestQaCheckpoint, serialized: string, entityId: string) {
  const corruptions = [
    '{',
    JSON.stringify({ ...checkpoint, virtualTimeMs: checkpoint.virtualTimeMs + 1 }),
    JSON.stringify({ ...checkpoint, step: { ...checkpoint.step, hudPrompt: 'wrong objective' } }),
    JSON.stringify({ ...checkpoint, pose: { ...checkpoint.pose, position: { x: 999, y: 0, z: 999 } } }),
  ];
  for (const bad of corruptions) await assert.rejects(restore(page, bad));
  assert.deepEqual((await read(page, 'inspect')).checkpoint, JSON.parse(serialized));
  const missing = await rays(page, 'missing-quest-target');
  assert(missing && !missing.ok && missing.probes.length === 0);

  await control(page, { kind: 'fault', fault: 'occlusion' });
  await stepFrames(page);
  const occlusion = await rays(page, entityId);
  assert(occlusion && !occlusion.ok && occlusion.probes.some(({ hitsTarget, productionPick }) =>
    !hitsTarget && productionPick), JSON.stringify(occlusion));
  await control(page, { kind: 'clear' });

  await control(page, { kind: 'fault', fault: 'beacon' });
  await stepFrames(page);
  const beacon = await read(page, 'auditBeaconAlignment');
  assert(!beacon.ok && beacon.driftPx !== null && beacon.driftPx > beacon.tolerancePx, JSON.stringify(beacon));
  await control(page, { kind: 'clear' });

  await control(page, { kind: 'fault', fault: 'blank' });
  const blank = await captureFrame(page);
  assert.deepEqual(blank.issues, ['E_BLANK_FRAME'], JSON.stringify(blank));
  await control(page, { kind: 'clear' });

  await control(page, { kind: 'fault', fault: 'budget' });
  const budget = await captureFrame(page);
  assert(budget.issues.includes('E_DRAW_CAP'), JSON.stringify(budget));
  await control(page, { kind: 'clear' });

  await control(page, { kind: 'fault', fault: 'leak' });
  await stepFrames(page);
  await control(page, { kind: 'sample' });
  const leak = await captureFrame(page);
  assert.deepEqual(leak.issues, ['E_RESOURCE_STABILITY'], JSON.stringify(leak));
  await control(page, { kind: 'clear' });
  return { rejectedCheckpoints: corruptions.length, missing, occlusion, beacon, blank, budget, leak };
}

export async function runQuest(browser: Browser, url: string, directory: string, input?: string) {
  const repo = resolve(import.meta.dirname, '../../../..');
  const fixture = await loadFixture((path) => readFile(resolve(repo, path), 'utf8'));
  const quest = createVisualQuest(fixture.scenes);
  const played = playQuest(quest.harness);
  assert.equal(played.session.view().outcome, 'completed');
  assert.equal(played.checkpoints.length, 2, 'Expected both fixture objectives');
  assert.deepEqual(playQuest(quest.harness).checkpoints, played.checkpoints, 'The bot replay is unstable');
  const raw: unknown = input ? JSON.parse(await readFile(input, 'utf8')) : played.checkpoints;
  const serialized = (Array.isArray(raw) ? raw : [raw]).map((item: unknown) => JSON.stringify(item));
  assert(serialized.length > 0, 'Quest input contains no checkpoints');
  await writeFile(join(directory, 'quest-checkpoints.json'), JSON.stringify(serialized.map((json) => JSON.parse(json) as unknown), null, 2) + '\n');

  const { page, errors } = await openPage(browser, url, QUEST_VIEWPORT, QUEST_ROOM, 'clean', false, true);
  const stepRecords = [];
  const keys = new Set<string>();
  try {
    const initial = await snapshot(page);
    const browserTimeMs = await page.evaluate(() => Date.now());
    assert(browserTimeMs > QUEST_EPOCH && (browserTimeMs - QUEST_EPOCH) % FRAME_QUANTUM_MS === 0);
    console.log(`[390 quest] Booted after ${String(initial.frames)} draws`);
    const hook = await page.evaluate(() => {
      const descriptor = Object.getOwnPropertyDescriptor(window, '__GAME_QA__');
      return descriptor && !descriptor.writable && !descriptor.configurable && Object.isFrozen(descriptor.value) &&
        Object.keys(descriptor.value as object).sort().join(',') ===
        'auditBeaconAlignment,auditRaycastHitbox,auditRenderHealth,auditSpatialLayout,inspect,teleport';
    });
    assert(hook, 'Quest QA exposes an unexpected or writable browser API');
    const lifecycle = await resources(page, errors);
    console.log(`[390 quest] ${String(lifecycle.health.swaps)} room swaps with stable geometries and textures`);

    async function jump(json: string) {
      const node = quest.harness.createSession(json);
      const before = await snapshot(page);
      const result = await restore(page, json);
      assert.deepEqual(result.checkpoint, JSON.parse(json), 'Browser did not restore the complete bot checkpoint');
      node.send({ type: 'drawRandom' });
      assert.deepEqual(result.nextRandom, node.snapshot().context.random, 'Restored RNG diverged');
      const ready = await waitQuestReady(page, result.checkpoint.pose.roomId, before.frames, errors);
      await stepFrames(page, 20);
      const rendered = await read(page, 'inspect');
      const { position, yaw } = rendered.player;
      const expected = result.checkpoint.pose;
      assert(position && Math.hypot(position.x - expected.position.x, position.y - expected.position.y,
        position.z - expected.position.z) < 1e-6, 'Rendered actor pose diverged from checkpoint');
      assert(yaw !== null && Math.abs(Math.atan2(Math.sin(yaw - expected.facingYawRadians),
        Math.cos(yaw - expected.facingYawRadians))) < 1e-6, 'Rendered actor heading diverged from checkpoint');
      return { pose: rendered.player, ready, checkpoint: result.checkpoint, nextRandom: result.nextRandom };
    }

    // Start with the last step before seeing any earlier objective, then jump back.
    const reverseOrder = [];
    for (const json of [...serialized].reverse()) {
      const { checkpoint } = await jump(json);
      reverseOrder.push(requireValue(checkpoint.step, 'step').stepId);
    }
    const beforeFault = await read(page, 'inspect');

    for (const json of serialized) {
      const restored = await jump(json);
      const { hudPrompt: objectiveText, targetEntityId, targetRoomId: roomId, questId, stepId } =
        requireValue(restored.checkpoint.step, 'checkpoint objective');
      const key = `${questId}/${stepId}`;
      assert(!keys.has(key), `Duplicate quest step ${key}`);
      keys.add(key);
      const prefix = `quest-${questId}-${stepId}`;
      const shots: { png: Buffer; label: string; file: string }[] = [];
      async function shot(index: 0 | 1 | 2 | 3) {
        const file = `${prefix}-${SLUGS[index]}.png`;
        const png = await page.screenshot({ path: join(directory, file), type: 'png', scale: 'css' });
        assert.deepEqual(pngSize(png), QUEST_VIEWPORT);
        shots.push({ file, png, label: PANELS[index] });
      }
      await control(page, { kind: 'arrive' });
      await stepFrames(page, 20);
      const arrival = (await read(page, 'inspect')).player;
      const spawn = quest.harness.createSession(json).view().spawn.position;
      assert(arrival.position && Math.hypot(arrival.position.x - spawn.x,
        arrival.position.y - spawn.y, arrival.position.z - spawn.z) < 1e-6, 'Arrival did not place player at spawn');
      await shot(0);

      await control(page, { kind: 'focus' });
      const clockBefore = await read(page, 'inspect');
      const paused = await read(page, 'inspect');
      assert.equal(paused.browserTimeMs, clockBefore.browserTimeMs, 'Page clock advanced without a step');
      assert.equal(paused.frames, clockBefore.frames, 'A frame ran without advancing the page clock');
      await stepFrames(page, 32);
      const clockAfter = await read(page, 'inspect');
      assert.equal(clockAfter.browserTimeMs - clockBefore.browserTimeMs, 32 * FRAME_QUANTUM_MS);
      assert(clockAfter.frames > clockBefore.frames, 'Clock steps produced no animation frame');
      const health = await captureFrame(page);
      assert(health.ok, JSON.stringify(health));
      const raycast = requireValue(await rays(page, targetEntityId), 'raycast audit');
      assert(raycast.ok, JSON.stringify(raycast));
      const spatial = await read(page, 'auditSpatialLayout');
      assert(spatial.ok, JSON.stringify(spatial));
      const beacon = await read(page, 'auditBeaconAlignment');
      assert(beacon.ok, JSON.stringify(beacon));
      assert.equal(await page.locator('.town-quest-hud').textContent(), objectiveText);
      await shot(1);

      await control(page, { kind: 'overhead' });
      await stepFrames(page, 2);
      const debug = (await read(page, 'inspect')).debug;
      assert(debug && debug.polygons === spatial.polygons && debug.polygons > 0 && debug.hitboxes > 0);
      await shot(2);

      await control(page, { kind: 'focus' });
      await stepFrames(page, 32);
      const inDialogue = quest.harness.createSession(json).view().objectives.some(({ kind }) => kind === 'dialogue');
      if (inDialogue) {
        await control(page, { kind: 'dialogue' });
      } else {
        const tap = requireValue((await rays(page, targetEntityId))?.probes[4], 'center quest ray');
        assert(tap.hitsTarget && tap.productionPick && tap.pick?.kind === 'item');
        await page.mouse.click(tap.x, tap.y);
        assert.equal((await read(page, 'inspect')).lastTap, tap.pick.id);
      }
      const afterTap = await read(page, 'inspect');
      const dialogue = requireValue(afterTap.objectives.find(({ kind }) => kind === 'dialogue'), 'live quest dialogue');
      assert(dialogue.kind === 'dialogue' && dialogue.canAdvance && dialogue.line.vocabIds.length > 0);
      assert.equal(await page.locator('.town-quest-dialogue p').textContent(), dialogue.line.text);
      const glossary = [];
      for (const id of dialogue.line.vocabIds) {
        const entry = requireValue(quest.glossary[id], id);
        const button = page.getByRole('button', { name: entry.word, exact: true });
        const box = requireValue(await button.boundingBox(), 'glossary chip');
        assert(box.x >= 0 && box.y >= 0 && box.x + box.width <= QUEST_VIEWPORT.width &&
          box.y + box.height <= QUEST_VIEWPORT.height && box.height >= 44, 'Glossary chip is clipped or undersized');
        await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
        assert.equal(await page.locator('output').textContent(), entry.meaning);
        glossary.push({ id, ...entry });
      }
      await shot(3);
      const resumedDialogue = await jump(JSON.stringify(afterTap.checkpoint));
      assert.deepEqual((await read(page, 'inspect')).objectives, afterTap.objectives, 'Restored dialogue changed lines');

      const sheet = `${prefix}-contact.png`;
      await writeContactSheet(page, join(directory, sheet), `Coquí Quest / ${stepId}`, [shots]);
      const record = {
        key, questId, stepId, objectiveText, targetEntityId, roomId, drawCalls: requireValue(health.frame, 'drawn frame').drawCalls,
        arrival, restored, debug, dialogue, dialogueCheckpoint: resumedDialogue.checkpoint, glossary, clock: { before: clockBefore.browserTimeMs,
          after: clockAfter.browserTimeMs, drawnFrames: clockAfter.frames - clockBefore.frames },
        audits: { raycast, spatial, beacon, health }, panels: shots.map(({ file, label }) => ({ file, label })),
        sheet, stateFile: `${prefix}.json`,
      };
      await writeFile(join(directory, record.stateFile), JSON.stringify(record, null, 2) + '\n');
      stepRecords.push(record);
      console.log(`[390 quest] ${key} · 9 BVH rays, ${String(record.drawCalls)} draws, 4 PNGs`);
    }

    // Re-establish a step snapshot before testing negative controls. Run the
    // planted resource case last because it replaces the final ledger sample.
    const original = JSON.stringify(beforeFault.checkpoint);
    const lastRestored = await jump(original);
    await control(page, { kind: 'focus' });
    await stepFrames(page, 20);
    const negative = await negativeControls(page, lastRestored.checkpoint, original,
      requireValue(lastRestored.checkpoint.step, 'fault target').targetEntityId);
    const after = await snapshot(page);
    assert.deepEqual([...errors, ...after.errors], [], 'Quest browser errors');
    await send(page, { kind: 'dispose' });
    return {
      fixture: QUEST_ID, viewport: QUEST_VIEWPORT, boot: { epoch: QUEST_EPOCH, browserTimeMs, frames: initial.frames, stats: initial.stats },
      bot: { events: played.events, movementTicks: played.session.movementTicks }, reverseOrder, lifecycle,
      steps: stepRecords, negative, assets: after.assets, critic: 'pending independent review',
    };
  } finally {
    await page.close();
  }
}
