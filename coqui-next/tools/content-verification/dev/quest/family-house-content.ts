import { readFile, stat } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { loadFamilyHouseQuests, TownPackLoader } from '@coqui/content';
import {
  createExtendedDeclarativeQuestSchema, createWorldIdSchemas, type ExtendedDeclarativeQuest,
  type ExtendedQuestStep, type QuestLine,
} from '@coqui/contracts';
import { fail, GateFailure, type Finding } from './report.ts';

export const houseSource = 'coqui-next/packages/core/content/quests/family_house';
const alias = /^q(0[0-9]|1[0-5])$/u;

export function selectHouse(args: readonly string[]): number | 'all' | null {
  if (args.length !== 1 || args[0] === undefined) return null;
  if (args[0] === 'family_house') return 'all';
  const match = alias.exec(args[0]);
  return match ? Number(match[1]) : null;
}

export async function readHouse(repo: string, selection: number | 'all') {
  const read = (file: string) => readFile(resolve(repo, file), 'utf8');
  const town = await new TownPackLoader(read).load('es');
  const house = await loadFamilyHouseQuests(read, town);
  const quests = selection === 'all' ? house.quests : house.quests.slice(selection, selection + 1);
  const prefix = selection === 'all' ? house.quests : house.quests.slice(0, selection + 1);
  return { house, town, quests, prefix, repo, source: join(repo, houseSource) };
}

export type HouseCandidate = Awaited<ReturnType<typeof readHouse>>;

export function validateHouse(candidate: HouseCandidate) {
  const schema = createExtendedDeclarativeQuestSchema(createWorldIdSchemas(candidate.house.world));
  for (const [index, quest] of candidate.prefix.entries()) {
    const suffix = String(index).padStart(2, '0');
    const file = join(candidate.source, `q${suffix}.json`);
    const parsed = schema.safeParse(quest);
    if (!parsed.success) {
      throw new GateFailure(parsed.error.issues.map((issue) => ({
        file, path: issue.path.map((key) => typeof key === 'number' ? key : String(key)),
        rule: 'quest.schema', message: issue.message,
      })));
    }
    if (quest.questId !== `quest_house_${suffix}`) fail(file, 'quest.identity', 'Quest ID differs from its source filename.', ['questId']);
  }
}

function mermaidText(value: string): string {
  // Mermaid entity codes decode after parsing the quoted label.
  return value.replace(/["#&<>\r\n]/gu, (char) => `#${String(char.charCodeAt(0))};`);
}

export function houseFlowchart(quests: readonly ExtendedDeclarativeQuest[]): string {
  const graph = ['flowchart TD'];
  for (const [questIndex, quest] of quests.entries()) {
    const base = `q${String(questIndex)}`;
    graph.push(`  subgraph ${base}["${mermaidText(quest.questId)}"]`);
    for (const [index, step] of quest.steps.entries()) {
      const id = `${base}s${String(index)}`;
      const next = index + 1 === quest.steps.length ? `${base}end` : `${base}s${String(index + 1)}`;
      const label = `${step.stepId} · ${step.trigger.kind} · ${step.hudPrompt}`;
      graph.push(`    ${id}["${mermaidText(label)}"]`);
      if (step.trigger.kind === 'choice') {
        for (const [optionIndex, option] of step.trigger.options.entries()) {
          const optionId = `${id}o${String(optionIndex)}`;
          graph.push(`    ${id} --> ${optionId}["${mermaidText(option.optionId)}"] --> ${next}`);
        }
      } else {
        graph.push(`    ${id} --> ${next}`);
      }
      if (step.skipIf.length) graph.push(`    ${id} -. "skip if ${mermaidText(step.skipIf.map(({ kind }) => kind).join(', '))}" .-> ${next}`);
    }
    graph.push(`    ${base}end["Complete"]`, '  end');
    if (questIndex > 0) graph.push(`  q${String(questIndex - 1)}end --> ${base}s0`);
  }
  return graph.join('\n') + '\n';
}

function lineSources(step: ExtendedQuestStep) {
  return [
    ...step.lines.map((line, index) => ({ line, path: ['lines', index] })),
    ...(step.helpLine ? [{ line: step.helpLine, path: ['helpLine'] }] : []),
    ...step.wrongHints.map(({ line }, index) => ({ line, path: ['wrongHints', index, 'line'] })),
    ...(step.trigger.kind === 'choice' ? step.trigger.options.flatMap(({ lines }, option) =>
      lines.map((line, index) => ({ line, path: ['trigger', 'options', option, 'lines', index] }))) : []),
  ];
}

export async function checkHouseLanguage(candidate: HouseCandidate, metrics: Record<string, unknown>) {
  const { town, house, source, repo } = candidate;
  const findings: Finding[] = [];
  const clips = new Set<string>();
  const vocab = new Set<string>();
  const taught = new Set<string>();
  let lines = 0;
  let hints = 0;
  let choices = 0;
  function inspect(line: QuestLine, file: string, path: readonly (string | number)[]) {
    lines += 1;
    const issue = (rule: string, message: string) => findings.push({ file, path, rule, message });
    if (!/\p{L}/u.test(line.text) || /[\p{Cc}<>]/u.test(line.text)) {
      issue('quest.pedagogy.spoken-cue', 'Expected a plain, pronounceable cue, including short reactions and speech models.');
    }
    const clip = line.audioClipId;
    const entry = clip === null ? undefined : town.audioManifest[clip];
    if (clip === null || !entry || !town.recordedClipIds.has(clip) || entry.text !== line.text || entry.speakerId !== line.speakerId) {
      issue('quest.audio.parity', `Missing or mismatched recorded line ${String(clip)}.`);
    } else {
      clips.add(clip);
    }
    for (const id of line.vocabIds) {
      vocab.add(id);
      if (!house.world.vocab.includes(id) || !Object.hasOwn(town.items, id) || line.vocabIds.indexOf(id) !== line.vocabIds.lastIndexOf(id)) {
        issue('quest.vocab', `Expected one declared Town vocabulary tag for ${id}.`);
      }
    }
  }
  // Canonical Ink compiles the catalogue as well as the selected playback knots.
  for (const [gender, knots] of Object.entries(house.cues)) {
    for (const [knot, cue] of Object.entries(knots)) {
      for (const [index, line] of cue.entries()) inspect(line, join(source, 'family_house.ink'), [gender, knot, index]);
    }
  }
  for (const quest of house.quests) {
    const file = join(source, `q${quest.questId.slice(-2)}.json`);
    for (const [index, step] of quest.steps.entries()) {
      const path = ['steps', index];
      if (!/\p{L}/u.test(step.hudPrompt) || /[\p{Cc}<>]/u.test(step.hudPrompt)) {
        findings.push({ file, path: [...path, 'hudPrompt'], rule: 'quest.pedagogy.objective', message: 'Expected a plain learner-facing objective.' });
      }
      hints += step.wrongHints.length + Number(step.helpLine !== undefined);
      const options = step.trigger.kind === 'choice' ? step.trigger.options : [];
      choices += options.length;
      for (const effect of [...step.effects, ...options.flatMap(({ effects }) => effects)]) {
        const id = effect.kind === 'teachVocab' ? effect.vocabId : effect.kind === 'recordCheck' ? effect.itemId : null;
        if (id === null) continue;
        taught.add(id);
        const item = town.items[id];
        if (!house.world.vocab.includes(id) || !item?.lemma.trim()) {
          findings.push({ file, path: [...path, 'effects'], rule: 'quest.vocab.effect',
            message: `Unknown or unlabeled Town vocabulary ${id}.` });
        }
      }
      for (const entry of lineSources(step)) inspect(entry.line, file, [...path, ...entry.path]);
    }
  }
  const absent = await Promise.all([...new Set([...house.world.audioClips, ...clips])].map(async (id) => {
    const record = town.audioManifest[id];
    const asset = record ? resolve(repo, record.assetPath) : join(source, 'world.json');
    const info = asset.startsWith(resolve(repo, 'content/town/es/audio') + '/') && /\.mp3$/iu.test(asset)
      ? await stat(asset).catch(() => null) : null;
    return clips.has(id) && info?.isFile() && info.size > 0 ? null : {
      file: asset, path: ['audioClips', id], rule: 'quest.audio.file', message: `Missing, unused or empty Family House recording ${id}.`,
    };
  }));
  findings.push(...absent.filter((finding) => finding !== null));
  if (house.inkCoverage.truncated || house.inkCoverage.unvisitedKnots.length > 0) {
    findings.push({ file: join(source, 'family_house.ink'), path: [], rule: 'quest.ink.coverage', message: 'Ink traversal must visit every knot without truncation.' });
  }
  metrics['language'] = { lines, hints, choiceOptions: choices, vocabTags: vocab.size, taughtOrCheckedVocab: taught.size, clips: clips.size,
    missingAudio: absent.filter((finding) => finding !== null).length, ink: house.inkCoverage,
    byGender: { boy: Object.keys(house.cues.boy).length, girl: Object.keys(house.cues.girl).length } };
  if (findings.length) throw new GateFailure(findings);
}
