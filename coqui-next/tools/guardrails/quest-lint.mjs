import { resolve } from "node:path";
import process from "node:process";
import { parseArgs } from "node:util";
import { runnerImport } from "vite";
import { z } from "zod";
import { formatQuestDiagnostic, parseQuestInput, QuestInputError, readQuestInput } from "./quest-input.mjs";
import { lintQuestLanguage, readLexicon } from "./quest-language.mjs";
import { record } from "./workspace.mjs";

export const defaultDictionary = resolve(import.meta.dirname, "../../../coqui/app/assets/dictionary/es-en.tsv");
export const defaultMaxLemmaRank = 5000;
const usage = "Usage: node quest-lint.mjs [--json] [--dictionary <es-en.tsv>] [--max-lemma-rank <rank>]"
  + " <quest.json> <world-manifest.json> <audio_manifest.json>";

const audioManifestSchema = z.object({
  schemaVersion: z.literal(1),
  clips: z.custom(record, "Expected a Town clip object keyed by ID."),
});
const audioEntrySchema = z.object({
  text: z.string().nullish(),
  speakerId: z.string().nullish(),
  recordedVoice: z.string().nullish(),
  metadata: z.object({ recorded: z.boolean().optional(), wave: z.number().optional() }).nullish(),
});

let contracts;
function loadContracts() {
  // The public export is TypeScript with extensionless internal imports.
  contracts ??= runnerImport("@coqui/contracts", {
    root: resolve(import.meta.dirname, "../.."),
    configFile: false,
    envDir: false,
  }).then((result) => result.module);
  return contracts;
}

function schemaDiagnostics(document, error, rule, prefix = []) {
  return error.issues.flatMap((issue) => {
    const path = [...prefix, ...issue.path];
    if (issue.code === "unrecognized_keys") {
      return issue.keys.map((key) => document.diagnostic([...path, key], rule, "Unknown field."));
    }
    return [document.diagnostic(path, rule, issue.message)];
  });
}

function audioState(clip) {
  const { recorded, wave } = clip.metadata ?? {};
  if (recorded !== false && (recorded === true || clip.recordedVoice?.trim())) return "recorded";
  // Legacy Spanish Town A2 entries omit wave, but still identify the pending
  // recording. A missing or empty clip must never stand in for one.
  if (clip.metadata && (wave === 2 || wave === undefined)
    && clip.text?.trim() && clip.speakerId?.trim()) return "a2";
  return "unrecorded";
}

function lintAudio(lines, audioClips, entries, questDoc, worldDoc, audioDoc, diagnostics, skipped) {
  const referenced = new Set();
  const used = new Map();
  const skip = (document, path, clipId) => {
    skipped.push(document.diagnostic(path, "quest.audio.a2-skip",
      "Unrecorded A2 clip " + JSON.stringify(clipId) + " was skipped."));
  };
  for (const { line, path } of lines) {
    const clipId = line.audioClipId;
    const clipPath = [...path, "audioClipId"];
    const report = (field, rule, message) => diagnostics.push(questDoc.diagnostic([...path, field], rule, message));
    if (clipId === null) {
      if (line.speakerId !== null) report("audioClipId", "quest.audio.missing", "NPC dialogue needs an audio clip ID.");
      continue;
    }
    referenced.add(clipId);
    const clip = entries.get(clipId);
    const id = JSON.stringify(clipId);
    if (!clip) {
      report("audioClipId", "quest.audio.missing", "No Town audio entry for " + id + ".");
      continue;
    }
    const state = audioState(clip);
    if (state === "unrecorded") {
      report("audioClipId", "quest.audio.unrecorded", "Town audio entry " + id + " must be recorded.");
      continue;
    }

    if (state === "a2") {
      skip(questDoc, clipPath, clipId);
    } else if (used.has(clipId)) {
      report("audioClipId", "quest.audio.reused",
        "Town clip " + id + " is already used at " + used.get(clipId) + ".");
    } else {
      const first = questDoc.diagnostic(clipPath, "", "");
      used.set(clipId, first.file + ":" + first.line);
    }
    if (clip.text !== line.text) {
      report("text", "quest.audio.text", "Dialogue text must match the text of Town clip " + id + " verbatim.");
    }
    if ((clip.speakerId ?? null) !== line.speakerId) {
      report("speakerId", "quest.audio.speaker", "Dialogue speaker must match the speaker of Town clip " + id + ".");
    }
  }

  audioClips.forEach((clipId, i) => {
    if (referenced.has(clipId)) return;
    const clip = entries.get(clipId);
    const id = JSON.stringify(clipId);
    const path = ["clips", clipId];
    if (!clip) {
      diagnostics.push(worldDoc.diagnostic(["audioClips", i], "quest.audio.missing", "No Town audio entry for " + id + "."));
    } else if (audioState(clip) === "a2") {
      skip(audioDoc, path, clipId);
    } else {
      diagnostics.push(audioDoc.diagnostic(path, "quest.audio.unused", "No quest dialogue uses Town clip " + id + "."));
    }
  });
}

function report(diagnostics, skipped = [], exitCode = diagnostics.length ? 1 : 0) {
  return { diagnostics, skipped, exitCode };
}

/**
 * Check named input texts ({ file, text }). world.audioClips is scoped to the candidate quest.
 * Returns path arrays, one-based source lines, skipped audio records and a CLI-compatible exit code.
 */
export async function lintQuest({ quest, world, audio, dictionary, maxLemmaRank = defaultMaxLemmaRank }) {
  try {
    if (!Number.isSafeInteger(maxLemmaRank) || maxLemmaRank < 1) {
      throw new QuestInputError("quest-lint.mjs", "Maximum lemma rank must be a positive integer.");
    }
    const questDoc = parseQuestInput(quest);
    const worldDoc = parseQuestInput(world);
    const audioDoc = parseQuestInput(audio);
    const { WorldManifestSchema, createWorldIdSchemas, createDeclarativeQuestSchema } = await loadContracts();
    const manifest = WorldManifestSchema.safeParse(worldDoc.value);
    if (!manifest.success) return report(schemaDiagnostics(worldDoc, manifest.error, "quest.world"));
    const content = createDeclarativeQuestSchema(createWorldIdSchemas(manifest.data)).safeParse(questDoc.value);
    if (!content.success) return report(schemaDiagnostics(questDoc, content.error, "quest.schema"));

    const source = audioManifestSchema.safeParse(audioDoc.value);
    if (!source.success) return report(schemaDiagnostics(audioDoc, source.error, "quest.input"), [], 2);
    const entries = new Map();
    const inputErrors = [];
    for (const id of manifest.data.audioClips) {
      if (!Object.hasOwn(source.data.clips, id)) continue;
      const entry = audioEntrySchema.safeParse(source.data.clips[id]);
      if (entry.success) entries.set(id, entry.data);
      else inputErrors.push(...schemaDiagnostics(audioDoc, entry.error, "quest.input", ["clips", id]));
    }
    if (inputErrors.length) return report(inputErrors, [], 2);

    const lexicon = readLexicon(dictionary ?? readQuestInput(defaultDictionary));
    const lines = content.data.steps.flatMap((step, i) =>
      step.lines.map((line, j) => ({ line, path: ["steps", i, "lines", j] })));
    const diagnostics = [];
    const skipped = [];
    lintAudio(lines, manifest.data.audioClips, entries, questDoc, worldDoc, audioDoc, diagnostics, skipped);
    lintQuestLanguage(lines, questDoc, lexicon, maxLemmaRank, diagnostics);
    return report(diagnostics, skipped);
  } catch (error) {
    if (!(error instanceof QuestInputError)) throw error;
    return report([error.diagnostic], [], 2);
  }
}

async function main() {
  let json = false;
  let result;
  try {
    const { values, positionals } = parseArgs({
      options: {
        json: { type: "boolean" },
        dictionary: { type: "string" },
        "max-lemma-rank": { type: "string" },
        help: { type: "boolean" },
      },
      allowPositionals: true,
    });
    json = values.json;
    if (values.help) {
      process.stdout.write(usage + "\n");
      return;
    }
    if (positionals.length !== 3) throw new QuestInputError("quest-lint.mjs", usage);
    const [quest, world, audio] = positionals.map(readQuestInput);
    const maxLemmaRank = Number(values["max-lemma-rank"] ?? defaultMaxLemmaRank);
    result = await lintQuest({
      quest, world, audio, maxLemmaRank,
      dictionary: values.dictionary === undefined ? undefined : readQuestInput(values.dictionary),
    });
  } catch (error) {
    const { diagnostic } = error instanceof QuestInputError
      ? error : new QuestInputError("quest-lint.mjs", error.message);
    result = report([diagnostic], [], 2);
  }

  if (json) {
    process.stdout.write(JSON.stringify(result, null, 2) + "\n");
  } else {
    for (const diagnostic of [...result.diagnostics, ...result.skipped]) {
      process.stderr.write(formatQuestDiagnostic(diagnostic) + "\n");
    }
    const summary = "quest-lint: " + result.diagnostics.length + " error(s), " + result.skipped.length + " skipped.";
    (result.exitCode === 0 ? process.stdout : process.stderr).write(summary + "\n");
  }
  process.exitCode = result.exitCode;
}

if (process.argv[1] === import.meta.filename) await main();
