import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import process from "node:process";
import { test } from "node:test";
import { fileURLToPath, URL } from "node:url";
import { lintQuest } from "../quest-lint.mjs";
import { audioFixture, manifestFixture, questFixture } from "./quest-fixture.mjs";

const json = (file, value) => ({ file, text: JSON.stringify(value, null, 2) });
const fixtures = (quest = questFixture(), world = manifestFixture(), audio = audioFixture()) => ({
  quest: json("fetch-cup.json", quest), world: json("world.json", world), audio: json("audio_manifest.json", audio),
});
const location = ({ file, line, path, rule }) => ({ file, line, path, rule });
const npcLine = ["steps", 0, "lines", 0];
const otherNpcLine = ["steps", 1, "lines", 0];
const learnerLine = ["steps", 0, "lines", 1];

test("the scoped bijection passes with the repo dictionary and ignores unrelated global clips", async () => {
  const audio = audioFixture();
  audio.clips.unrelated = { recordedVoice: "other-voice" };
  const input = fixtures(undefined, undefined, audio);
  const result = await lintQuest(input);
  assert.deepEqual(result, { diagnostics: [], skipped: [], exitCode: 0 });
  assert.deepEqual(await lintQuest(input), result);
});

test("a known clip ID missing from Town audio reports the exact quest field", async () => {
  const audio = audioFixture();
  delete audio.clips.takeCup;
  const result = await lintQuest(fixtures(undefined, undefined, audio));
  assert.equal(result.exitCode, 1);
  assert.deepEqual(result.diagnostics.map(location), [
    { file: "fetch-cup.json", line: 35, path: [...npcLine, "audioClipId"], rule: "quest.audio.missing" },
  ]);
  assert.match(result.diagnostics[0].message, /takeCup/u);
});

test("a null clip is an error for a spoken NPC line", async () => {
  const quest = questFixture();
  quest.steps[0].lines[0].audioClipId = null;
  const world = manifestFixture();
  world.audioClips.shift();
  const result = await lintQuest(fixtures(quest, world));
  assert.deepEqual(result.diagnostics.map(location), [
    { file: "fetch-cup.json", line: 35, path: [...npcLine, "audioClipId"], rule: "quest.audio.missing" },
  ]);
});

test("glossary failures point to the exact learner line", async () => {
  const quest = questFixture();
  quest.steps[0].lines[1].text = "¿Zzzinventadísimo?";
  const result = await lintQuest(fixtures(quest));
  assert.equal(result.exitCode, 1);
  assert.deepEqual(result.diagnostics.map(location), [
    { file: "fetch-cup.json", line: 42, path: [...learnerLine, "text"], rule: "quest.glossary" },
  ]);
  assert.match(result.diagnostics[0].message, /zzzinventadísimo/u);
});

test("QF02 enforces the 80-character HUD boundary at the prompt's own location", async () => {
  const quest = questFixture();
  quest.steps[0].hudPrompt = "A".repeat(80);
  assert.equal((await lintQuest(fixtures(quest))).exitCode, 0);
  quest.steps[0].hudPrompt += "A";
  const result = await lintQuest(fixtures(quest));
  assert.equal(result.exitCode, 1);
  assert.deepEqual(result.diagnostics.map(location), [
    { file: "fetch-cup.json", line: 10, path: ["steps", 0, "hudPrompt"], rule: "quest.schema" },
  ]);
  assert.match(result.diagnostics[0].message, /80/u);
});

test("normalized duplicate NPC lines fail across steps and speakers", async () => {
  const quest = questFixture();
  const audio = audioFixture();
  audio.clips.findKey.text = quest.steps[1].lines[0].text = "¡TOMA, LA TAZA!";
  const result = await lintQuest(fixtures(quest, undefined, audio));
  assert.equal(result.exitCode, 1);
  assert.deepEqual(result.diagnostics.map(location), [
    { file: "fetch-cup.json", line: 63, path: [...otherNpcLine, "text"], rule: "quest.repetition" },
  ]);
  assert.match(result.diagnostics[0].message, /fetch-cup\.json:34 steps\[0\]\.lines\[0\]\.text/u);
});

test("stemmed bigrams catch near-repeated NPC lines without matching learner lines", async () => {
  const quest = questFixture();
  const audio = audioFixture();
  const first = "Toma la taza y deja la llave en la mesa.";
  audio.clips.takeCup.text = quest.steps[0].lines[0].text = first;
  quest.steps[0].lines[1].text = first;
  audio.clips.findKey.text = quest.steps[1].lines[0].text = "Toma la taza y deja la llave en la mesas.";
  const result = await lintQuest(fixtures(quest, undefined, audio));
  assert.deepEqual(result.diagnostics.map(location), [
    { file: "fetch-cup.json", line: 63, path: [...otherNpcLine, "text"], rule: "quest.repetition" },
  ]);
  assert.match(result.diagnostics[0].message, /bigram Jaccard 1\.000/u);
});

test("a scoped recorded clip without a dialogue line fails at the manifest entry", async () => {
  const world = manifestFixture();
  world.audioClips.unshift("unused.clip");
  const audio = audioFixture();
  audio.clips = { "unused.clip": { recordedVoice: "voice-a" }, ...audio.clips };
  const result = await lintQuest(fixtures(undefined, world, audio));
  assert.deepEqual(result.diagnostics.map(location), [
    { file: "audio_manifest.json", line: 4, path: ["clips", "unused.clip"], rule: "quest.audio.unused" },
  ]);
});

test("a missing unreferenced scoped ID fails at the world manifest", async () => {
  const world = manifestFixture();
  world.audioClips.unshift("missing");
  const result = await lintQuest(fixtures(undefined, world));
  assert.deepEqual(result.diagnostics.map(location), [
    { file: "world.json", line: 13, path: ["audioClips", 0], rule: "quest.audio.missing" },
  ]);
});

test("one recorded clip cannot back two spoken lines", async () => {
  const quest = questFixture();
  const world = manifestFixture();
  world.audioClips.pop();
  Object.assign(quest.steps[1].lines[0], quest.steps[0].lines[0]);
  const result = await lintQuest(fixtures(quest, world));
  assert.deepEqual(result.diagnostics.map(location), [
    { file: "fetch-cup.json", line: 64, path: [...otherNpcLine, "audioClipId"], rule: "quest.audio.reused" },
    { file: "fetch-cup.json", line: 63, path: [...otherNpcLine, "text"], rule: "quest.repetition" },
  ]);
});

test("audio text must be verbatim and audio must match the speaker", async () => {
  const audio = audioFixture();
  audio.clips.takeCup.text = "Toma la taza!";
  audio.clips.takeCup.speakerId = "papa";
  const result = await lintQuest(fixtures(undefined, undefined, audio));
  assert.deepEqual(result.diagnostics.map(location), [
    { file: "fetch-cup.json", line: 34, path: [...npcLine, "text"], rule: "quest.audio.text" },
    { file: "fetch-cup.json", line: 33, path: [...npcLine, "speakerId"], rule: "quest.audio.speaker" },
  ]);
});

test("a provided learner clip participates in the bijection", async () => {
  const quest = questFixture();
  quest.steps[0].lines[1].audioClipId = "learner";
  const world = manifestFixture();
  world.audioClips.push("learner");
  const audio = audioFixture();
  audio.clips.learner = { recordedVoice: "voice-c", speakerId: null, text: "Gracias." };
  assert.equal((await lintQuest(fixtures(quest, world, audio))).exitCode, 0);

  audio.clips.learner.speakerId = "mama";
  const result = await lintQuest(fixtures(quest, world, audio));
  assert.deepEqual(result.diagnostics.map(location), [
    { file: "fetch-cup.json", line: 41, path: [...learnerLine, "speakerId"], rule: "quest.audio.speaker" },
  ]);
});

test("pending wave 2 and legacy implicit A2 entries are reported and skipped", async () => {
  const world = manifestFixture();
  world.audioClips.push("legacy");
  const audio = audioFixture();
  audio.clips.takeCup.metadata = { wave: 2, recorded: false };
  audio.clips.legacy = {
    text: "¡Buenos días! ¿Todo bien en el apartamento?",
    speakerId: "duena",
    metadata: { dur: 3.56, tok: 26, cat: "greet" },
  };
  const result = await lintQuest(fixtures(undefined, world, audio));
  assert.equal(result.exitCode, 0);
  assert.deepEqual(result.diagnostics, []);
  assert.deepEqual(result.skipped.map(location), [
    { file: "fetch-cup.json", line: 35, path: [...npcLine, "audioClipId"], rule: "quest.audio.a2-skip" },
    { file: "audio_manifest.json", line: 20, path: ["clips", "legacy"], rule: "quest.audio.a2-skip" },
  ]);
});

test("a referenced empty Town entry fails at the clip ID with no A2 skip", async () => {
  const audio = audioFixture();
  audio.clips.takeCup = {};
  const result = await lintQuest(fixtures(undefined, undefined, audio));
  assert.equal(result.exitCode, 1);
  assert.deepEqual(result.diagnostics.map(location), [
    { file: "fetch-cup.json", line: 35, path: [...npcLine, "audioClipId"], rule: "quest.audio.unrecorded" },
  ]);
  assert.deepEqual(result.skipped, []);
});

test("a pending A2 clip still has to match the NPC line's text and speaker", async () => {
  const quest = questFixture();
  const world = manifestFixture();
  const audio = audioFixture();
  quest.steps[0].lines[0].audioClipId = world.audioClips[0] = "pending";
  audio.clips.pending = { ...audio.clips.findKey, metadata: { wave: 2 } };
  const result = await lintQuest(fixtures(quest, world, audio));
  assert.equal(result.exitCode, 1);
  assert.deepEqual(result.diagnostics.map(location), [
    { file: "fetch-cup.json", line: 34, path: [...npcLine, "text"], rule: "quest.audio.text" },
    { file: "fetch-cup.json", line: 33, path: [...npcLine, "speakerId"], rule: "quest.audio.speaker" },
  ]);
  assert.deepEqual(result.skipped.map(location), [
    { file: "fetch-cup.json", line: 35, path: [...npcLine, "audioClipId"], rule: "quest.audio.a2-skip" },
  ]);
});

test("explicitly unrecorded wave 1 audio fails even with a recordedVoice field", async () => {
  const audio = audioFixture();
  audio.clips.takeCup.metadata.recorded = false;
  const result = await lintQuest(fixtures(undefined, undefined, audio));
  assert.deepEqual(result.diagnostics.map(location), [
    { file: "fetch-cup.json", line: 35, path: [...npcLine, "audioClipId"], rule: "quest.audio.unrecorded" },
  ]);
  assert.deepEqual(result.skipped, []);
});

test("inherited clip property names never satisfy an audio lookup", async () => {
  const quest = questFixture();
  const world = manifestFixture();
  quest.steps[0].lines[0].audioClipId = world.audioClips[0] = "toString";
  const result = await lintQuest(fixtures(quest, world));
  assert.deepEqual(result.diagnostics.map(location), [
    { file: "fetch-cup.json", line: 35, path: [...npcLine, "audioClipId"], rule: "quest.audio.missing" },
  ]);
});

test("exact glossary forms resolve NFC spellings using the best actual lemma rank", async () => {
  const quest = questFixture();
  quest.steps[0].lines = [{ speakerId: null, text: "¡DA\u0301MELO!", audioClipId: null, vocabIds: [] }];
  quest.steps[1].lines = [];
  const world = manifestFixture();
  world.audioClips = [];
  const input = fixtures(quest, world);
  input.dictionary = {
    file: "lexicon.tsv",
    text: "L\tdar\tto give\nL\tdecir\tto say\nF\tdámelo\tdecir|dar\n",
  };
  assert.equal((await lintQuest({ ...input, maxLemmaRank: 1 })).exitCode, 0);
  quest.steps[0].lines[0].text = "Dámelos";
  const result = await lintQuest({ ...input, quest: json("fetch-cup.json", quest) });
  assert.equal(result.diagnostics[0].rule, "quest.glossary");
  assert.match(result.diagnostics[0].message, /dámelos/u);
});

test("frequency rejects known words past the band and accepts the configured boundary", async () => {
  const input = fixtures();
  input.dictionary = {
    file: "lexicon.tsv",
    text: "L\ttomar\tto take\nL\tla\tthe\nL\ttaza\tcup\nL\tgracias\tthanks\n"
      + "L\taquí\there\nL\testar\tto be\nL\tllave\tkey\nF\ttoma\ttomar\nF\testá\testar\n",
  };
  const result = await lintQuest({ ...input, maxLemmaRank: 6 });
  assert.deepEqual(result.diagnostics.map(location), [
    { file: "fetch-cup.json", line: 63, path: [...otherNpcLine, "text"], rule: "quest.frequency" },
  ]);
  assert.match(result.diagnostics[0].message, /"llave".*rank 7/u);
  assert.equal((await lintQuest({ ...input, maxLemmaRank: 7 })).exitCode, 0);
  assert.equal((await lintQuest({ ...input, maxLemmaRank: 0 })).exitCode, 2);
});

test("world IDs and quest IDs are checked by the public QF02 schemas", async () => {
  const quest = questFixture();
  quest.steps[0].lines[0].audioClipId = "foreign";
  const invalidQuest = await lintQuest(fixtures(quest));
  assert.deepEqual(invalidQuest.diagnostics.map(location), [
    { file: "fetch-cup.json", line: 35, path: [...npcLine, "audioClipId"], rule: "quest.schema" },
  ]);
  const world = manifestFixture();
  world.audioClips.push("findKey");
  const invalidWorld = await lintQuest(fixtures(undefined, world));
  assert.deepEqual(invalidWorld.diagnostics.map(location), [
    { file: "world.json", line: 15, path: ["audioClips", 2], rule: "quest.world" },
  ]);
});

test("syntax and duplicate JSON keys fail as input errors at the source line", async () => {
  const input = fixtures();
  input.audio.text = '{\r\n  "schemaVersion": 1,\r\n  "clips": {\r\n    "takeCup": {},\r\n    "take\\u0043up": {}\r\n  }\r\n}';
  const result = await lintQuest(input);
  assert.equal(result.exitCode, 2);
  assert.deepEqual(result.diagnostics.map(location), [
    { file: "audio_manifest.json", line: 5, path: ["clips", "takeCup"], rule: "quest.input" },
  ]);
  input.audio.text = '{\n  "schemaVersion": }';
  const invalid = await lintQuest(input);
  assert.equal(invalid.exitCode, 2);
  assert.equal(invalid.diagnostics[0].line, 2);
});

test("CLI emits structured and readable diagnostics from any directory", (t) => {
  const cwd = mkdtempSync(join(tmpdir(), "coqui-quest-lint-"));
  t.after(() => rmSync(cwd, { recursive: true, force: true }));
  const input = fixtures();
  const cli = fileURLToPath(new URL("../quest-lint.mjs", import.meta.url));
  const args = [input.quest.file, input.world.file, input.audio.file];
  const run = (...options) => spawnSync(process.execPath, [cli, ...options, ...args], { cwd, encoding: "utf8" });
  for (const { file, text } of Object.values(input)) writeFileSync(join(cwd, file), text);
  const passed = run("--json");
  assert.equal(passed.status, 0, passed.stderr);
  assert.deepEqual(JSON.parse(passed.stdout), { diagnostics: [], skipped: [], exitCode: 0 });

  const broken = audioFixture();
  delete broken.clips.takeCup;
  writeFileSync(join(cwd, input.audio.file), JSON.stringify(broken));
  const structured = run("--json");
  assert.equal(structured.status, 1, structured.stderr);
  assert.deepEqual(JSON.parse(structured.stdout).diagnostics.map(location), [
    { file: "fetch-cup.json", line: 35, path: [...npcLine, "audioClipId"], rule: "quest.audio.missing" },
  ]);
  const readable = run();
  assert.equal(readable.status, 1);
  assert.match(readable.stderr, /^fetch-cup\.json:35 \[quest\.audio\.missing\] steps\[0\]\.lines\[0\]\.audioClipId/u);

  const invalid = run("--max-lemma-rank", "0", "--json");
  assert.equal(invalid.status, 2);
  assert.equal(JSON.parse(invalid.stdout).diagnostics[0].rule, "quest.input");
});
