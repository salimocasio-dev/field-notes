import { Buffer } from 'node:buffer';
import console from 'node:console';
import process from 'node:process';
import assert from 'node:assert/strict';
import { readFile, writeFile } from 'node:fs/promises';
import { basename, dirname, join, resolve } from 'node:path';

const [input, notesFile] = process.argv.slice(2);
assert(input && notesFile, 'Usage: check:critic <report.json> <critic-round.json> [--template]');
const reportPath = resolve(input);
const report = JSON.parse(await readFile(reportPath, 'utf8'));
assert(report.mode === 'visual' && report.visual?.images?.length, 'Use a visual run with PNG captures');
const images = new Map(report.visual.images.map((image) => [image.key, image]));
assert.equal(images.size, report.visual.images.length, 'Duplicate frame key in machine report');
assert.equal(images.size, report.rooms.length * 4, 'Missing visual frames');

if (process.argv.includes('--template')) {
  const template = {
    runId: report.runId,
    commit: report.commit,
    reviewer: '',
    round: 1,
    frames: [...images.keys()].map((key) => ({ key, reference: '', observation: '', defects: null })),
  };
  await writeFile(notesFile, JSON.stringify(template, null, 2) + '\n', { flag: 'wx' });
} else {
  const review = JSON.parse(await readFile(notesFile, 'utf8'));
  assert.equal(review.runId, report.runId, 'Critic round references a different run');
  assert.equal(review.commit, report.commit, 'Critic round references a different commit');
  assert(typeof review.reviewer === 'string' && review.reviewer.trim(), 'Independent reviewer name required');
  assert(Number.isInteger(review.round) && review.round > 0, 'Positive critic round required');
  assert(Array.isArray(review.frames), 'Critic frames required');
  const seen = new Set();
  const observations = new Set();
  const defects = [];
  for (const frame of review.frames) {
    const image = images.get(frame.key);
    assert(image && !seen.has(frame.key), `Unknown or duplicate frame: ${frame.key}`);
    seen.add(frame.key);
    assert(typeof frame.reference === 'string' && frame.reference.trim(), `Reference needed: ${frame.key}`);
    assert(typeof frame.observation === 'string' && frame.observation.trim(), `View-specific observation needed: ${frame.key}`);
    const observation = frame.observation.trim().toLowerCase();
    assert(!observations.has(observation), `Repeated observation: ${frame.key}`);
    observations.add(observation);
    assert(Array.isArray(frame.defects), `An explicit defects list is needed: ${frame.key}`);
    for (const defect of frame.defects) {
      assert(['fake', 'clipping', 'floating', 'other'].includes(defect.kind) &&
        typeof defect.subject === 'string' && defect.subject.trim() &&
        typeof defect.detail === 'string' && defect.detail.trim(), `Incomplete finding: ${frame.key}`);
      defects.push(`${frame.key} ${defect.kind} ${defect.subject}: ${defect.detail}`);
    }
    assert.equal(basename(image.file), image.file, `Invalid image path: ${frame.key}`);
    const png = await readFile(join(dirname(reportPath), image.file));
    assert(png.subarray(0, 8).equals(Buffer.from('89504e470d0a1a0a', 'hex')), `Missing PNG: ${frame.key}`);
  }
  assert.equal(seen.size, images.size, 'Critic round is missing a per-frame review');
  assert.equal(defects.length, 0, defects.join('\n'));
  assert.equal(report.findings.length + report.browserErrors.length + report.failures.length, 0,
    'Machine report still has failures');
  console.log(`Recorded independent critic round ${review.round} by ${review.reviewer} for ${review.runId}, ${seen.size} frames and zero reported defects.`);
}
