import {
  WorldManifestSchema, createExtendedDeclarativeQuestSchema, createWorldIdSchemas,
  type ExtendedDeclarativeQuest, type ExtendedQuestStep, type WorldManifest,
} from '@coqui/contracts';
import { compileAndCheckInk, createInkStory, type InkCoverage, type ValidatedInkJson } from './ink';
import { freezeJson, own, readJson, type ReadText } from './read-text';
import { TownPackLoader, type LoadedTownPack } from './town-pack';

const ROOT = 'coqui-next/packages/core/content/quests/family_house';
const INK_FILE = `${ROOT}/family_house.ink`;
const QUEST_NUMBERS = Array.from({ length: 16 }, (_, number) => String(number).padStart(2, '0'));

export type FamilyHouseGender = 'boy' | 'girl';
type Line = ExtendedQuestStep['lines'][number];
type Cues = Readonly<Record<string, readonly Line[]>>;
type FamilyHouseInk = Pick<LoadedFamilyHouseQuests, 'ink' | 'inkCoverage'> & {
  readonly getCue: (knot: string, gender: FamilyHouseGender) => readonly Line[];
};

export interface LoadedFamilyHouseQuests {
  readonly world: WorldManifest;
  readonly quests: readonly ExtendedDeclarativeQuest[];
  readonly ink: ValidatedInkJson;
  readonly inkCoverage: InkCoverage;
  /** Exact recorded lines by gender and playback knot. See the package README for cue timing. */
  readonly cues: Readonly<Record<FamilyHouseGender, Cues>>;
  readonly houseTurns: NonNullable<LoadedTownPack['houseTurns']>;
}

/** Load the authored Spanish pack with the caller's Town inventory, or load the canonical Town pack. */
export async function loadFamilyHouseQuests(
  readText: ReadText, town?: LoadedTownPack, mode: 'source' | 'precompiled' = 'source',
): Promise<LoadedFamilyHouseQuests> {
  const [worldInput, questFiles, source, pack] = await Promise.all([
    readJson(readText, `${ROOT}/world.json`),
    Promise.all(QUEST_NUMBERS.map((number) => readJson(readText, `${ROOT}/q${number}.json`))),
    mode === 'source' ? readText(INK_FILE) : undefined,
    town ?? new TownPackLoader(readText).load('es'),
  ]);
  if (pack.houseTurns === null || pack.language.code !== 'es-PR') {
    throw new TypeError('Family House requires the Spanish Town pack and its house turns.');
  }
  const world = WorldManifestSchema.parse(worldInput);
  const schema = createExtendedDeclarativeQuestSchema(createWorldIdSchemas(world));
  const quests = questFiles.map((value) => schema.parse(value));
  validateChain(quests, own(pack.rooms, 'family_house_front')?.id);

  const usedClips = new Set<string>();
  const validateLine = (line: Line, location: string): void => {
    const clipId = line.audioClipId;
    if (clipId === null) throw new TypeError(`${location} requires recorded Family House audio.`);
    const entry = own(pack.audioManifest, clipId);
    if (entry === undefined || entry.metadata['recorded'] !== true || !pack.recordedClipIds.has(clipId)) {
      throw new TypeError(`${location} references missing recorded audio "${clipId}".`);
    }
    if (entry.text !== line.text || entry.speakerId !== line.speakerId) {
      throw new TypeError(`${location} text or speaker differs from recorded audio "${clipId}".`);
    }
    usedClips.add(clipId);
  };
  const steps = quests.flatMap((quest) => quest.steps);
  for (const step of steps) {
    const options = step.trigger.kind === 'choice' ? step.trigger.options : [];
    for (const line of [
      ...step.lines, ...(step.helpLine ? [step.helpLine] : []),
      ...step.wrongHints.map((hint) => hint.line), ...options.flatMap((option) => option.lines),
    ]) validateLine(line, step.stepId);
  }

  const { ink, inkCoverage, getCue } = source === undefined
    ? await loadPrecompiledInk()
    : await loadSourceInk(source, world);
  const knots = new Set(inkCoverage.visitedKnots.filter((knot) => knot !== 'catalogue'));
  for (const step of steps) {
    if (step.inkKnot === undefined) continue;
    const [root] = step.inkKnot.split('.');
    if (root === undefined || !knots.has(root)) {
      throw new TypeError(`${step.stepId} references an unknown Ink knot "${step.inkKnot}".`);
    }
    knots.add(step.inkKnot);
  }
  const loadCues = (gender: FamilyHouseGender): Cues => Object.fromEntries(
    [...knots].map((knot) => {
      const lines = getCue(knot, gender);
      for (const line of lines) validateLine(line, `${knot} (${gender})`);
      return [knot, lines];
    }),
  );
  const cues = { boy: loadCues('boy'), girl: loadCues('girl') };
  for (const clipId of world.audioClips) {
    if (!usedClips.has(clipId)) throw new TypeError(`Family House declares unused audio "${clipId}".`);
  }
  for (const step of steps) {
    if (step.lines.length > 0 && Object.hasOwn(cues.boy, `${step.stepId}_result`)) {
      throw new TypeError(`${step.stepId} has both JSON and Ink result lines.`);
    }
  }
  validateSpeechCues(steps, pack.houseTurns, cues.boy);
  return freezeJson({ world, quests, ink, inkCoverage, cues, houseTurns: pack.houseTurns });
}

async function loadSourceInk(source: string, world: WorldManifest): Promise<FamilyHouseInk> {
  const checked = await compileAndCheckInk({ filename: INK_FILE, source, manifest: world });
  if (!checked.ok) {
    throw new TypeError(checked.diagnostics.map((issue) =>
      `${issue.file}:${String(issue.line)} ${issue.message}`,
    ).join('\n'));
  }
  return {
    ink: checked.json,
    inkCoverage: checked.coverage,
    getCue: (knot, gender) => resolveCue(checked.json, knot, gender),
  };
}

async function loadPrecompiledInk(): Promise<FamilyHouseInk> {
  const { default: artifact } = await import('./family-house-ink.generated.json');
  const cues: LoadedFamilyHouseQuests['cues'] = artifact.cues;
  return {
    // The generator writes only a successful source-mode load, and tests verify parity.
    ink: artifact.ink as ValidatedInkJson,
    inkCoverage: artifact.inkCoverage,
    getCue(knot, gender) {
      const lines = own(cues[gender], knot);
      if (lines === undefined || lines.length === 0) {
        throw new TypeError(`Missing precompiled Family House Ink cue "${knot}" (${gender}).`);
      }
      return lines;
    },
  };
}

function validateSpeechCues(
  steps: readonly ExtendedQuestStep[], turns: LoadedFamilyHouseQuests['houseTurns'], cues: Cues,
): void {
  const slots = new Map(turns.slots.map((slot) => [slot.id, slot]));
  for (const { stepId, trigger } of steps) {
    const speech = trigger.kind === 'speech' ? trigger : trigger.kind === 'choice' ? trigger.speech : null;
    if (speech === null || speech.turnKind === 'tutorial') continue;
    const slot = slots.get(speech.turnSlotId);
    if (slot?.shape !== speech.turnKind || (slot.stepName !== stepId && `${slot.stepName}_speech` !== stepId)) {
      throw new TypeError(`${stepId} references an invalid Family House speech slot "${speech.turnSlotId}".`);
    }
    slots.delete(slot.id);
    const models = slot.shape === 'plain' ? [`${stepId}_model`] : slot.options.map(({ id }) => `${stepId}_${id}_model`);
    const redirects = slot.redirects.map((_, index) => `${stepId}_redirect${String(index + 1)}`);
    for (const cue of [...models, ...redirects]) {
      if (!Object.hasOwn(cues, cue)) throw new TypeError(`${stepId} references a missing Ink cue "${cue}".`);
    }
  }
  if (slots.size > 0) throw new TypeError(`Unused Family House speech slots: ${[...slots.keys()].join(', ')}.`);
}

function validateChain(quests: readonly ExtendedDeclarativeQuest[], entryRoom: string | undefined): void {
  let previous: ExtendedDeclarativeQuest | undefined;
  const stepIds = new Set<string>();
  for (const [index, quest] of quests.entries()) {
    const expectedId = `quest_house_${QUEST_NUMBERS[index] ?? ''}`;
    const expectedRoom = previous?.steps.at(-1)?.targetRoomId ?? entryRoom;
    const expectedPrerequisites = previous === undefined ? [] : [previous.questId];
    if (quest.questId !== expectedId || quest.startRoomId !== expectedRoom ||
        quest.prerequisites.length !== expectedPrerequisites.length ||
        quest.prerequisites[0] !== expectedPrerequisites[0]) {
      throw new TypeError(`Invalid Family House quest chain at "${expectedId}".`);
    }
    for (const step of quest.steps) {
      if (stepIds.has(step.stepId)) throw new TypeError(`Duplicate Family House step "${step.stepId}".`);
      stepIds.add(step.stepId);
    }
    previous = quest;
  }
}

function resolveCue(ink: ValidatedInkJson, knot: string, gender: FamilyHouseGender): readonly Line[] {
  const story = createInkStory(ink);
  story.variablesState.$('learner_is_girl', gender === 'girl');
  try {
    story.ChoosePathString(knot);
  } catch (cause) {
    throw new TypeError(`Unknown Family House Ink cue "${knot}".`, { cause });
  }
  const lines: Line[] = [];
  while (story.canContinue) {
    const text = story.Continue()?.trim();
    const tags = story.currentTags ?? [];
    if (!text && tags.length === 0) continue;
    const tag = (key: string) => tags
      .filter((entry) => entry.startsWith(`${key}:`))
      .map((entry) => entry.slice(key.length + 1).trim());
    const [speakerId, ...moreSpeakers] = tag('speaker');
    const [audioClipId, ...moreClips] = tag('audio');
    if (!text || !speakerId || !audioClipId || moreSpeakers.length > 0 || moreClips.length > 0) {
      throw new TypeError(`Ink cue "${knot}" (${gender}) requires one speaker and recorded clip per line.`);
    }
    lines.push({ speakerId, text, audioClipId, vocabIds: tag('vocab').flatMap((value) => value.split(',').map((id) => id.trim())) });
  }
  if (lines.length === 0 || story.currentChoices.length > 0) {
    throw new TypeError(`Ink cue "${knot}" (${gender}) must play lines and end without choices.`);
  }
  return lines;
}
