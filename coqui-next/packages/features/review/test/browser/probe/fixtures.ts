import {
  makeAddedWord, makeSkillRecord, Mulberry32, skillRecordToJson, SPANISH, wordProgressKey,
  type ReviewPair, type SkillRecord,
} from '@coqui/contracts';
import { PalabrasStore } from '@coqui/progress';
import { createFakeHost, FakeKeyValueStore } from '@coqui/testing';
import type { ReviewData, ReviewSentence, ReviewWord, WordPicture } from '../../../src/data';
import type { ChoiceItem, ReviewTarget } from '../../../src/items';
import type { ReviewPlanner } from '../../../src/planner';
import type { ReviewSessionOptions } from '../../../src/session';

// The same course as the unit tests' rig, without vitest: twelve words, each with two sentences and a picture.
const START = new Date(2026, 10, 23, 12).getTime();
const DAY = 86_400_000;
const terms = ['libro', 'mesa', 'luna', 'perro', 'leche', 'reloj', 'fruta', 'silla', 'vaso', 'café', 'mano', 'piedra'];
const meanings = ['book', 'table', 'moon', 'dog', 'milk', 'clock', 'fruit', 'chair', 'glass', 'coffee', 'hand', 'stone'];

function model(): { data: ReviewData; pairs: ReviewPair[]; pictures: Map<string, WordPicture> } {
  const sentences: ReviewSentence[] = [];
  const words = terms.map((word, n): ReviewWord => {
    const index = sentences.length;
    const build = ['veo', 'una', word];
    const cue = {
      clip: `sentence-${String(n)}`, story: 'done', text: build.join(' '), tokens: build, forbidden: [word],
      picture: null, forHearing: true, forBuilding: true,
    };
    sentences.push(cue, {
      ...cue, clip: `alternate-${String(n)}`, text: `tengo ${word}`, tokens: ['tengo', word],
      picture: `word_assets/picture-${String(n)}.png`, forBuilding: false,
    });
    return {
      word, place: 'room', solo: `solo-${String(n)}`, meaning: meanings[n] ?? null, scoring: 'cual',
      apart: [], meaningApart: [],
      pairLines: [
        { clip: `pair-${String(n)}`, story: null, text: `Busco ${word}.` },
        { clip: `alt-pair-${String(n)}`, story: 'done', text: `Mira ${word}.` },
      ],
      sentences: [index, index + 1], where: [{ sentence: index + 1, others: ['word_assets/other.png', 'word_assets/third.png'] }],
      say: [{
        clip: `model-${String(n)}`, story: 'done', text: cue.text, before: '', forms: [word], picture: null,
      }],
    };
  });
  const pictures = new Map(words.map(({ word }) => [word, { yes: `word_assets/${word}.png`, no: 'word_assets/other.png' }]));
  const pairs = words.map(({ word, solo }): ReviewPair => ({
    word, say: solo ?? '', scene: 'room',
    yes: { scene: null, set: {}, cam: [] }, no: { scene: null, set: {}, cam: [] },
  }));
  return { data: { words, sentences }, pairs, pictures };
}

function recordFor(due: number, n: number): Partial<SkillRecord> {
  return { n, etapa: 4, due, ultima: START - DAY, gap: 1, aciertos: [START - DAY, START - 2 * DAY] };
}

export interface Scenario {
  /** How many of the course's words are due. */
  readonly count: number;
  /** Words added by the learner (they become written-meaning rounds). */
  readonly added: readonly (readonly [string, string])[];
  /** The play game of the first bonus round: build, match or say; or `hear` and `where` crafted by hand. */
  readonly bonus: 'build' | 'match' | 'say' | 'hear' | 'where';
  /** The review is not available for this course. */
  readonly unavailable: boolean;
  /** Words can be added where there is nothing to review. */
  readonly canAdd: boolean;
}

export function services(scenario: Scenario) {
  const host = createFakeHost();
  host.clock.set(START);
  const keys = new FakeKeyValueStore([[PalabrasStore.storageKey, JSON.stringify({
    palabras: Object.fromEntries(terms.slice(0, scenario.count).map((word, index) => [wordProgressKey(word), {
      w: word, ear: skillRecordToJson(makeSkillRecord(recordFor(START + (index - scenario.count) * 1_000, 3))),
      mouth: skillRecordToJson(makeSkillRecord()),
    }])),
    cuentos: {},
    oidos: { done: 1 },
  })]]);
  const progress = new PalabrasStore(keys, host.clock, { palabrasJsScheduler: false });
  for (const [word, meaning] of scenario.added) progress.addAddedWord(makeAddedWord({ word, meaning, addedAt: START }));
  const kind = scenario.bonus === 'match' ? 1 : scenario.bonus === 'say' ? 2 : 0;
  const storage = new FakeKeyValueStore([['coqui.review.repaso.kind.es', String(kind)]]);
  const hear = (word: string, at: number): ChoiceItem => ({
    kind: 'hear', word, text: `veo una ${word}`, clip: { id: `sentence-${String(at)}` },
    choices: terms.slice(at, at + 3).map((label, index) => ({ label, speaker: { id: `solo-${String(at + index)}` } })), answer: 0,
  });
  const options: ReviewSessionOptions = {
    ...model(), audio: host.clipPlayer, speech: host.speechListener, phoneVoice: host.phoneVoice,
    progress, clock: host.clock, language: SPANISH, rng: new Mulberry32(21), storage,
    loadPictures: () => Promise.resolve(true),
    ...(scenario.bonus === 'hear' ? { selectBonus: (_planner: ReviewPlanner, targets: readonly ReviewTarget[]) => {
      const target = targets[0];
      return target ? hear(target.word, Math.max(0, terms.indexOf(target.word))) : null;
    } } : {}),
    ...(scenario.bonus === 'where' ? { selectBonus: (planner: ReviewPlanner, targets: readonly ReviewTarget[]) => {
      const target = targets[0];
      return target ? planner.whereItem(target, 3) : null;
    } } : {}),
  };
  return { options, host, progress };
}
