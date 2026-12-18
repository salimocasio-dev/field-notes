import console from 'node:console';
import process from 'node:process';
import assert from 'node:assert/strict';
import { readFile, writeFile } from 'node:fs/promises';
import { dirname, resolve } from 'node:path';
import { collectEvidence } from './critic-evidence.mjs';

const [input, notesFile] = process.argv.slice(2);
assert(input && notesFile, 'Usage: check:critic <report.json> <critic-round.json> [--template]');
const reportPath = resolve(input);
const report = JSON.parse(await readFile(reportPath, 'utf8'));
const images = await collectEvidence(dirname(reportPath), report);

if (process.argv.includes('--template')) {
  const template = {
    runId: report.runId,
    commit: report.commit,
    reviewer: '',
    independent: false,
    round: 1,
    steps: report.quest.steps.map(({ key, sheet, stateFile }) => ({
      key, sheet, stateFile, nextAction: '', observations: '',
    })),
    frames: [...images].map(([key, { file }]) => ({ key, file, reference: '', observation: '', defects: null })),
  };
  await writeFile(notesFile, JSON.stringify(template, null, 2) + '\n', { flag: 'wx' });
  console.log(`Validated ${images.size} PNGs and ${report.quest.steps.length} quest step bundles. Wrote an unsigned critic template.`);
} else {
  const review = JSON.parse(await readFile(notesFile, 'utf8'));
  assert.equal(review.runId, report.runId, 'Critic round references a different run');
  assert.equal(review.commit, report.commit, 'Critic round references a different commit');
  assert(typeof review.reviewer === 'string' && review.reviewer.trim() && review.independent === true,
    'Independent reviewer name and attestation required');
  assert(Number.isInteger(review.round) && review.round >= 1 && review.round <= 3, 'Critic round must be 1–3');
  assert(Array.isArray(review.steps), 'Critic step summaries required');
  const stepKeys = new Set(report.quest.steps.map(({ key }) => key));
  for (const step of review.steps) {
    assert(stepKeys.delete(step.key), `Unknown or duplicate quest step: ${step.key}`);
    const state = report.quest.steps.find(({ key }) => key === step.key);
    assert(step.sheet === state.sheet && step.stateFile === state.stateFile, `Wrong step evidence: ${step.key}`);
    assert(typeof step.nextAction === 'string' && step.nextAction.trim() &&
      typeof step.observations === 'string' && step.observations.trim(), `Missing clarity assessment: ${step.key}`);
  }
  assert.equal(stepKeys.size, 0, 'Critic round is missing quest step reviews');
  assert(Array.isArray(review.frames), 'Critic frames required');
  const seen = new Set();
  const observations = new Set();
  const defects = [];
  for (const frame of review.frames) {
    const image = images.get(frame.key);
    assert(image && !seen.has(frame.key), `Unknown or duplicate frame: ${frame.key}`);
    seen.add(frame.key);
    assert.equal(frame.file, image.file, `Wrong reviewed PNG: ${frame.key}`);
    assert(typeof frame.reference === 'string' && frame.reference.trim(), `Reference needed: ${frame.key}`);
    assert(typeof frame.observation === 'string' && frame.observation.trim(), `View-specific observation needed: ${frame.key}`);
    const observation = frame.observation.trim().toLowerCase();
    assert(!observations.has(observation), `Repeated observation: ${frame.key}`);
    observations.add(observation);
    assert(Array.isArray(frame.defects), `An explicit defects list is needed: ${frame.key}`);
    for (const defect of frame.defects) {
      assert(['fake', 'clipping', 'floating', 'clarity', 'beacon', 'legibility', 'safe-area', 'other'].includes(defect.kind) &&
        typeof defect.subject === 'string' && defect.subject.trim() &&
        typeof defect.detail === 'string' && defect.detail.trim(), `Incomplete finding: ${frame.key}`);
      defects.push(`${frame.key} ${defect.kind} ${defect.subject}: ${defect.detail}`);
    }
  }
  assert.equal(seen.size, images.size, 'Critic round is missing a per-frame review');
  assert.equal(defects.length, 0, defects.join('\n'));
  console.log(`Recorded independent critic round ${review.round} by ${review.reviewer} for ${review.runId}, ${seen.size} frames and zero reported defects.`);
}
