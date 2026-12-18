import assert from 'node:assert/strict';
import { Buffer } from 'node:buffer';
import { readFile } from 'node:fs/promises';
import { basename, join } from 'node:path';

const QUEST_LABELS = ['Arrival', 'Objective + beacon', 'Navmesh + hitboxes', 'Dialogue + glossary'];
const PNG = Buffer.from('89504e470d0a1a0a', 'hex');

function artifact(dir, file, extension) {
  assert(typeof file === 'string' && basename(file) === file && file.endsWith(extension), 'Invalid local artifact filename');
  return join(dir, file);
}

async function png(dir, file, width, height) {
  const bytes = await readFile(artifact(dir, file, '.png'));
  assert(bytes.length > 40 && bytes.subarray(0, 8).equals(PNG), `Missing PNG data: ${file}`);
  assert.equal(bytes.readUInt32BE(16), width, `PNG width: ${file}`);
  assert.equal(bytes.readUInt32BE(20), height, `PNG height: ${file}`);
}

export async function collectEvidence(dir, report) {
  assert.equal(report.findings.length + report.browserErrors.length + report.failures.length, 0,
    'Machine report still has failures');
  const images = new Map();
  const files = new Set();
  const add = async (key, file, width, height, metadata = {}) => {
    assert(!images.has(key) && !files.has(file), `Duplicate visual evidence: ${key}`);
    await png(dir, file, width, height);
    images.set(key, { file, ...metadata });
    files.add(file);
  };

  if (report.mode === 'visual') {
    const legacy = report.visual?.images;
    assert(legacy?.length > 0, 'Use a complete visual run');
    assert.equal(legacy.length, report.rooms.length * 4, 'Missing legacy visual frames');
    for (const { key, file, width, height } of legacy) await add(key, file, width, height);
  }

  const quest = report.quest;
  assert(quest?.steps?.length > 0, 'Missing quest step evidence');
  assert.deepEqual(quest.viewport, { width: 390, height: 844 });
  const checkpoints = JSON.parse(await readFile(join(dir, 'quest-checkpoints.json'), 'utf8'));
  assert.equal(checkpoints.length, quest.steps.length);
  assert.deepEqual(quest.reverseOrder, [...quest.steps].reverse().map(({ stepId }) => stepId));
  assert(quest.boot.frames > 0 && quest.boot.stats.draws > 0 && quest.lifecycle.health.ok &&
    quest.lifecycle.ready.length === 22 && quest.lifecycle.health.swaps === 20, 'Missing boot or room swap evidence');
  const samples = quest.lifecycle.health.samples;
  assert(samples.length === 22 && samples[0].roomId !== samples[1].roomId && samples.every((sample, index) => {
    const baseline = samples[index % 2];
    return sample.roomId === baseline.roomId && sample.serial === samples[0].serial + index &&
      sample.geometries > 0 && sample.textures > 0 &&
      sample.geometries === baseline.geometries && sample.textures === baseline.textures;
  }), 'Missing per-room GPU resource evidence');
  assert(quest.negative.rejectedCheckpoints === 4 && quest.negative.missing.ok === false &&
    quest.negative.occlusion.ok === false && quest.negative.beacon.ok === false &&
    quest.negative.blank.issues.includes('E_BLANK_FRAME') && quest.negative.budget.issues.includes('E_DRAW_CAP') &&
    quest.negative.leak.issues.includes('E_RESOURCE_STABILITY'), 'Missing negative controls');
  for (const [index, step] of quest.steps.entries()) {
    const { key, objectiveText, targetEntityId, roomId, drawCalls, audits, panels, sheet, stateFile } = step;
    assert(key && objectiveText && targetEntityId && roomId, 'Missing quest state');
    assert.deepEqual(JSON.parse(await readFile(artifact(dir, stateFile, '.json'), 'utf8')), step);
    assert.deepEqual(step.restored.checkpoint, checkpoints[index], `Checkpoint mismatch: ${key}`);
    assert.equal(step.restored.checkpoint.step.hudPrompt, objectiveText);
    assert.equal(step.restored.checkpoint.pose.roomId, roomId);
    const liveDialogue = JSON.parse(step.dialogueCheckpoint.worldSnapshot).context.dialogue;
    assert(liveDialogue?.roomId === roomId && liveDialogue.lineIndex === step.dialogue.lineIndex &&
      step.dialogue.canAdvance, `Missing live dialogue checkpoint: ${key}`);
    assert(step.restored.nextRandom.state.length > 0 && step.clock.after > step.clock.before &&
      step.clock.drawnFrames > 0 && step.arrival.position && step.debug.hitboxes > 0 &&
      step.debug.polygons > 0 && step.dialogue.kind === 'dialogue' && step.dialogue.line.text &&
      step.glossary.length > 0 && step.glossary.every(({ word, meaning }) => word && meaning),
    `Missing replay, overlay, or dialogue evidence: ${key}`);
    const { raycast, spatial, beacon, health } = audits;
    assert(raycast.ok && raycast.entityId === targetEntityId && raycast.inFrame && raycast.bvhMeshes > 0 &&
      raycast.probes.length === 9 && new Set(raycast.probes.map(({ x, y }) => `${x},${y}`)).size === 9 &&
      raycast.probes.every(({ hitsTarget, firstHitBvh, productionPick }) => hitsTarget && firstHitBvh && productionPick),
    `Missing 3×3 BVH evidence: ${key}`);
    assert(spatial.ok && spatial.doorways.length > 0 && spatial.polygons > 0 &&
      spatial.doorways.every(({ approachClear, landingClear }) => approachClear && landingClear),
    `Missing doorway and navmesh evidence: ${key}`);
    assert(beacon.ok && beacon.unobstructed && beacon.screen.visible && beacon.driftPx <= beacon.tolerancePx,
      `Missing beacon evidence: ${key}`);
    assert(health.ok && health.frame.webgl2 && health.frame.width === 390 && health.frame.height === 844 &&
      health.frame.triangles > 0 && health.frame.litCoverage >= 0.05 &&
      health.frame.range >= 12 && drawCalls > 0 && drawCalls <= health.cap && drawCalls === health.frame.drawCalls,
    `Missing draw and framebuffer evidence: ${key}`);
    assert.deepEqual(panels.map(({ label }) => label), QUEST_LABELS, `Missing contact sheet panels: ${key}`);
    assert(!files.has(sheet), `Duplicate sheet: ${sheet}`);
    await png(dir, sheet, 724, 467);
    files.add(sheet);
    for (const { label, file } of panels) await add(`quest/${key}/${label}`, file, 390, 844, { sheet, stateFile });
  }
  return images;
}
