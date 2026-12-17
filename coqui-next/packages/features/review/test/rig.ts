import {
  makeSkillRecord, Mulberry32, skillRecordToJson, SPANISH, wordProgressKey,
  type ReviewPair, type SkillRecord, type SpeechResult,
} from '@coqui/contracts';
import { PalabrasStore } from '@coqui/progress';
import { createFakeHost, FakeKeyValueStore } from '@coqui/testing';
import { expect, vi } from 'vitest';
import type { ReviewData, ReviewSentence, ReviewWord, WordPicture } from '../src/data';
import { ReviewSession, type ReviewSessionOptions } from '../src/session';

// Deliberately mid-day in the host's local calendar.
export const START = new Date(2026, 10, 23, 12).getTime();
export const DAY = 86_400_000;

export function storeWith(
  records: readonly (readonly [string, Partial<SkillRecord>])[],
  options: { readonly story?: Readonly<Record<string, unknown>>; readonly heard?: Readonly<Record<string, number>>; readonly legacy?: boolean } = {},
) {
  const host = createFakeHost();
  host.clock.set(START);
  const keys = new FakeKeyValueStore([
    [PalabrasStore.storageKey, JSON.stringify({
      palabras: Object.fromEntries(records.map(([word, ear]) => [
        wordProgressKey(word), { w: word, ear: skillRecordToJson(makeSkillRecord(ear)), mouth: skillRecordToJson(makeSkillRecord()) },
      ])),
      cuentos: options.story ?? {},
      oidos: options.heard ?? {},
    })],
  ]);
  const progress = new PalabrasStore(keys, host.clock, { palabrasJsScheduler: options.legacy ?? false });
  return { ...host, keys, progress };
}

export const terms = ['libro', 'mesa', 'luna', 'perro', 'leche', 'reloj', 'fruta', 'silla', 'vaso', 'café', 'mano', 'piedra'];
const meanings = ['book', 'table', 'moon', 'dog', 'milk', 'clock', 'fruit', 'chair', 'glass', 'coffee', 'hand', 'stone'];

export function model(): { data: ReviewData; pairs: ReviewPair[]; pictures: Map<string, WordPicture> } {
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
  return { data: { words, sentences }, pictures, pairs };
}

export function rig(options: {
  readonly n?: number;
  readonly count?: number;
  readonly kind?: number;
  readonly practice?: boolean;
  readonly override?: Partial<ReviewSessionOptions>;
} = {}) {
  const { n = 3, count = 6, kind = 0, practice = false, override = {} } = options;
  const host = storeWith(terms.slice(0, count).map((word, index) => [word, {
    n, etapa: n === 0 ? 1 : 4, due: START + (practice ? DAY : (index - count) * 1_000),
    ultima: START - DAY, gap: 1, aciertos: [START - DAY, START - 2 * DAY],
  }]), { heard: { done: 1 } });
  const storage = new FakeKeyValueStore([['coqui.review.repaso.kind.es', String(kind)]]);
  const services = {
    ...model(), audio: host.clipPlayer, speech: host.speechListener, phoneVoice: host.phoneVoice,
    progress: host.progress, clock: host.clock, language: SPANISH, rng: new Mulberry32(21),
    storage, loadPictures: () => Promise.resolve(true), ...override,
  };
  const answer = vi.spyOn(host.progress, 'answer');
  const minutes = vi.spyOn(host.progress, 'addLearningMinutes');
  const streak = vi.spyOn(host.progress, 'recordStreakDay');
  const legacyMinutes = vi.spyOn(host.progress, 'addMinutes');
  const session = new ReviewSession(services);
  return { ...host, storage, services, session, answer, minutes, streak, legacyMinutes };
}

export function current(session: ReviewSession) {
  const round = session.getSnapshot().round;
  if (!round) throw new Error('No active review round');
  return round;
}

export async function open(session: ReviewSession) {
  await vi.waitFor(() => {
    expect(current(session).phase).toBe('answering');
  }, { interval: 2, timeout: 500 });
  return current(session);
}

export function correct(session: ReviewSession): void {
  const { item } = current(session);
  if (item.kind === 'build') {
    for (const word of item.order) session.choose(item.pool.indexOf(word));
  } else if (item.kind === 'match') {
    for (const [index, sound] of item.order.entries()) {
      session.speaker(sound);
      session.choose(index);
    }
  } else if (item.kind !== 'say') {
    session.choose(item.answer);
  }
}

export const heard = (alternatives: readonly string[], error: string | null = null): SpeechResult => ({
  alternatives, error, confidence: null, msToSound: 240,
});
