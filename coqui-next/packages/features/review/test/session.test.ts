import { makeAddedWord } from '@coqui/contracts';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ReviewSession, type ReviewSessionOptions } from '../src/session';
import { correct, current, DAY, heard, model, open, rig, START, storeWith } from './rig';

afterEach(() => vi.useRealTimers());

describe('review grading with the real progress store', () => {
  it('writes once for a first ear miss, asks for correction and returns without grading again', async () => {
    const { answer, clock, legacyMinutes, minutes, progress, session, streak } = rig();
    await session.start();
    const first = current(session);
    const { item, target } = first;
    if (!target || item.kind !== 'cual') throw new Error('Expected scored picture round');
    clock.advance(800);
    session.choose(1 - item.answer);
    session.choose(1 - item.answer);
    expect(current(session).phase).toBe('correcting');
    expect(answer.mock.calls).toEqual([[target.recordKey, 'ear', { ok: false, ms: 800, intro: false }]]);
    expect(progress.word(target.recordKey)?.ear.fallos).toBe(1);
    expect(session.getSnapshot().dashes.get(target.word)).toBe('wrong');
    session.next();
    expect(current(session).key).toBe(first.key);
    session.choose(item.answer);
    expect(current(session).phase).toBe('reveal');
    session.next();
    await open(session);
    correct(session);
    session.next();
    await open(session);
    correct(session);
    session.next();
    const back = await open(session);
    expect(back.again).toBe(true);
    expect(back.target?.word).toBe(target.word);
    expect(back.item.kind !== 'match' && back.item.clip.id).not.toBe(item.clip.id);
    correct(session);
    expect(answer).toHaveBeenCalledTimes(3);
    expect(session.getSnapshot().dashes.get(target.word)).toBe('wrong');
    clock.advance(59_200);
    session.close();
    session.close();
    expect(progress.minutes).toBe(1);
    expect(progress.streak).toBe(0);
    expect(minutes.mock.calls).toEqual([[1]]);
    expect(legacyMinutes).not.toHaveBeenCalled();
    expect(streak).not.toHaveBeenCalled();
  });

  it('guides a first encounter without a miss, penalty or return', async () => {
    const { answer, progress, session } = rig({ count: 0, override: { review: { only: ['libro'] } } });
    await session.start();
    const { item, target, guided } = current(session);
    if (!target || item.kind !== 'cual') throw new Error('Expected picture round');
    expect(guided).toBe(true);
    session.choose(1 - item.answer);
    expect(answer).not.toHaveBeenCalled();
    expect(session.getSnapshot().dashes.get(target.word)).toBe('pending');
    session.choose(item.answer);
    expect(answer.mock.calls).toEqual([[target.recordKey, 'ear', { ok: true, ms: 0, intro: true }]]);
    expect(progress.due('ear')).toEqual([]);
    expect(progress.word(target.recordKey)?.ear.fallos).toBe(0);
    session.next();
    expect(session.getSnapshot().screen).toBe('end');
    expect(session.getSnapshot().summary.map(({ ok }) => ok)).toEqual([true]);
    session.close();
  });

  it('grades a newly added word unaided and returns a miss three items later without another grade', async () => {
    const { answer, progress, services } = rig({ count: 0 });
    for (const word of ['zapato', 'parcha', 'mango', 'china', 'guagua']) {
      progress.addAddedWord(makeAddedWord({ word, meaning: 'meaning of ' + word, addedAt: START }));
    }
    const session = new ReviewSession(services);
    await session.start();
    const { item, target, guided } = current(session);
    if (!target || item.kind !== 'meaning') throw new Error('Expected an added word');
    expect(guided).toBe(false);
    session.choose((item.answer + 1) % item.choices.length);
    expect(current(session).phase).toBe('correcting');
    expect(progress.word(target.recordKey)?.ear.fallos).toBe(1);
    correct(session);
    for (let i = 0; i < 2; i++) {
      session.next();
      await open(session);
      correct(session);
    }
    session.next();
    const back = await open(session);
    expect(back.again).toBe(true);
    expect(back.target).toEqual(target);
    correct(session);
    expect(answer.mock.calls.filter(([key]) => key === target.recordKey)).toEqual([
      [target.recordKey, 'ear', { ok: false, ms: 0, intro: false }],
    ]);
    expect(session.getSnapshot().dashes.get(target.word)).toBe('wrong');
    session.close();
  });

  it('advances the first due review of a word heard in a story', async () => {
    const { answer, clock, progress, services } = rig({ count: 0 });
    const heardWord = progress.heard('libro');
    clock.set(heardWord.ear.due);
    const session = new ReviewSession(services);
    await session.start();
    expect(current(session).guided).toBe(false);
    correct(session);
    expect(answer.mock.calls).toEqual([['libro', 'ear', { ok: true, ms: 0, intro: false }]]);
    expect(progress.word('libro')?.ear.due).toBeGreaterThan(clock.nowMs());
    session.close();
  });

  it('uses intro for extra practice with an already met word', async () => {
    const { answer, progress, session } = rig({ n: 3, practice: true, count: 2 });
    await session.start();
    const { item, target } = current(session);
    if (!target || item.kind !== 'cual') throw new Error('Expected picture round');
    session.choose(1 - item.answer);
    expect(answer.mock.calls).toEqual([[target.recordKey, 'ear', { ok: false, ms: 0, intro: true }]]);
    expect(progress.word(target.recordKey)?.ear.fallos).toBe(0);
    expect(progress.word(target.recordKey)?.ear.etapa).toBe(4);
    session.close();
  });

  it('honors local same-day scheduling and summarizes the first response with a replay', async () => {
    const { clock, clipPlayer, minutes, session, storage, answer } = rig({ count: 2 });
    await session.start();
    const { target, item } = current(session);
    if (!target || item.kind !== 'cual') throw new Error('Expected scored picture round');
    clock.advance(250);
    session.choose(1 - item.answer);
    session.choose(item.answer);
    session.next();
    await open(session);
    correct(session);
    session.next();
    await open(session);
    correct(session);
    clock.advance(59_750);
    session.next();
    expect(session.getSnapshot().screen).toBe('end');
    const [missed, right] = session.getSnapshot().summary;
    expect(missed).toMatchObject({ ok: false, target, days: 0 });
    expect(right).toMatchObject({ ok: true, previousStage: 4, stage: 4 });
    if (!missed) throw new Error('Expected missed row');
    const calls = clipPlayer.calls.length;
    session.replaySummary(missed);
    await vi.waitFor(() => { expect(clipPlayer.calls.slice(calls)).toContainEqual(
      expect.objectContaining({ kind: 'play', clipId: missed.clip.id }),
    ); });
    expect(storage.read('coqui.review.repaso.last.es')).toContain(target.word);
    session.close();
    expect(minutes.mock.calls).toEqual([[1]]);
    expect(answer).toHaveBeenCalledTimes(2);
  });

  it('preserves the added record spelling and skips grading a removed own word', async () => {
    const { session, services, progress, phoneVoice, answer } = rig({ count: 3 });
    progress.addAddedWord(makeAddedWord({ word: 'Lápiz', meaning: 'pencil', addedAt: START }));
    phoneVoice.supportedLocales.add(services.language.recognitionLocale);
    await session.start();
    const { item, target } = current(session);
    if (!target || item.kind !== 'meaning') throw new Error('Expected learner’s word first');
    expect(target.recordKey).toBe(progress.word('lápiz')?.w);
    expect(phoneVoice.calls[0]?.text).toBe('Lápiz');
    progress.removeAddedWord('lápiz');
    session.choose(item.answer);
    expect(answer).not.toHaveBeenCalled();
    expect(progress.addedWord('Lápiz')).toBeNull();
    expect(session.getSnapshot().summary).toEqual([]);
    session.close();
  });
});

describe('scored picture readiness', () => {
  it.each([
    ['returns false', () => Promise.resolve(false), 0],
    ['rejects', () => Promise.reject(new Error('Picture unavailable')), 0],
    ['times out', () => new Promise<boolean>(() => undefined), 8_000],
  ] as const)('plays and grades a hearing round when the picture loader %s', async (_name, loader, waitMs) => {
    vi.useFakeTimers();
    const loadPictures = vi.fn(loader);
    const { answer, clipPlayer, session } = rig({ count: 3, override: { review: { only: ['libro'] }, loadPictures } });
    const [planned] = session.getSnapshot().plan.entries;
    expect(planned?.item.kind).toBe('cual');
    const starting = session.start();
    await vi.advanceTimersByTimeAsync(waitMs);
    await starting;
    const { item, target, phase } = current(session);
    if (item.kind !== 'hear') throw new Error('Expected a hearing replacement');
    expect(phase).toBe('answering');
    expect(target).toBe(planned?.target);
    expect(item.choices[item.answer]?.label).toBe('libro');
    expect(item.clip.id).toMatch(/^(sentence|alternate)-0$/);
    expect(loadPictures).toHaveBeenCalledOnce();
    expect(clipPlayer.calls.filter((call) => call.kind === 'play')).toEqual([
      expect.objectContaining({ clipId: item.clip.id }),
    ]);
    expect(answer).not.toHaveBeenCalled();
    correct(session);
    expect(answer.mock.calls).toEqual([['libro', 'ear', { ok: true, ms: 0, intro: false }]]);
    expect(session.getSnapshot().dashes.get('libro')).toBe('right');
    expect(session.getSnapshot().answers[0]?.item).toBe(item);
    session.next();
    expect(session.getSnapshot().summary).toMatchObject([{ item, clip: item.clip, text: item.text }]);
    session.close();
  });

  it('bases a miss and its single return on the actual hearing prompt', async () => {
    const loadPictures = vi.fn(() => Promise.resolve(false));
    const { answer, session } = rig({ count: 3, override: { review: { only: ['libro'] }, loadPictures } });
    await session.start();
    const { item, target } = current(session);
    if (item.kind !== 'hear') throw new Error('Expected a hearing replacement');
    session.choose((item.answer + 1) % item.choices.length);
    correct(session);
    session.next();
    const back = await open(session);
    expect(back).toMatchObject({ target, again: true, item: { kind: 'hear' } });
    expect(back.item).not.toMatchObject({ clip: item.clip });
    correct(session);
    session.next();
    expect(session.getSnapshot().screen).toBe('end');
    expect(session.getSnapshot().summary).toMatchObject([{ target, ok: false, item }]);
    expect(session.getSnapshot().dashes.get('libro')).toBe('wrong');
    expect(answer.mock.calls).toEqual([['libro', 'ear', { ok: false, ms: 0, intro: false }]]);
    expect(loadPictures).toHaveBeenCalledOnce();
    session.close();
  });

  it('uses fair pair audio even without a native hearing line, including on a picture return', async () => {
    const { data } = model();
    const loadPictures = vi.fn(() => Promise.resolve(false));
    const { answer, session } = rig({ count: 1, override: { data: { ...data, sentences: [] }, loadPictures } });
    await session.start();
    const { item, target } = current(session);
    if (item.kind !== 'hear') throw new Error('Expected pair audio');
    expect(item.clip.id).toMatch(/^(alt-)?pair-0$/);
    expect(item.choices[item.answer]?.label).toBe('libro');
    session.choose((item.answer + 1) % item.choices.length);
    correct(session);
    session.next();
    const back = await open(session);
    expect(back).toMatchObject({ target, again: true, item: { kind: 'hear', word: 'libro' } });
    expect(loadPictures).toHaveBeenCalledTimes(2);
    correct(session);
    session.next();
    expect(session.getSnapshot().screen).toBe('end');
    expect(answer.mock.calls).toEqual([['libro', 'ear', { ok: false, ms: 0, intro: false }]]);
    session.close();
  });

  it('uses meaning when the picture cue leaves no fair hearing tiles', async () => {
    const { data } = model();
    const words = data.words.slice(0, 3).map((word) => word.word === 'libro' ? {
      ...word, pairLines: [{ clip: 'pair-0', story: null, text: 'Veo un libro, una mesa y la luna.' }],
    } : word);
    const { services } = rig({ count: 0 });
    const { progress, clock } = storeWith([
      ['libro', { n: 2, etapa: 4, due: START - 1_000 }],
      ['mesa', { etapa: 4, due: START + DAY }],
      ['luna', { etapa: 4, due: START + DAY }],
    ]);
    const answer = vi.spyOn(progress, 'answer');
    const session = new ReviewSession({
      ...services, progress, clock, data: { words, sentences: [] }, loadPictures: () => Promise.resolve(false),
    });
    expect(session.getSnapshot().plan.entries[0]?.item.kind).toBe('cual');
    await session.start();
    expect(current(session).item).toMatchObject({ kind: 'meaning', word: 'libro' });
    correct(session);
    expect(session.getSnapshot().answers[0]?.item).toBe(current(session).item);
    expect(answer.mock.calls).toEqual([['libro', 'ear', { ok: true, ms: 0, intro: false }]]);
    session.close();
  });

  it('skips before playing or grading if neither non-picture game has fair distractors', async () => {
    const { data } = model();
    const { answer, clipPlayer, session } = rig({ count: 1, override: {
      data: { ...data, words: data.words.slice(0, 1) }, loadPictures: () => Promise.resolve(false),
    } });
    expect(session.getSnapshot().plan.entries[0]?.item.kind).toBe('cual');
    await session.start();
    expect(session.getSnapshot().dashes.get('libro')).toBe('skipped');
    expect(session.getSnapshot().screen).toBe('end');
    expect(clipPlayer.calls.filter((call) => call.kind === 'play')).toEqual([]);
    expect(answer).not.toHaveBeenCalled();
    session.close();
  });

  it('cancels an outstanding picture load without preparing or playing a replacement', async () => {
    vi.useFakeTimers();
    let rejectLoad: (error: Error) => void = () => undefined;
    const loading = new Promise<boolean>((_resolve, reject) => { rejectLoad = reject; });
    const loadPictures = vi.fn<NonNullable<ReviewSessionOptions['loadPictures']>>(() => loading);
    const { answer, clipPlayer, session } = rig({ count: 3, override: { review: { only: ['libro'] }, loadPictures } });
    const running = session.start();
    await vi.advanceTimersByTimeAsync(0);
    expect(current(session)).toMatchObject({ phase: 'opening', item: { kind: 'cual' } });
    const calls = [...clipPlayer.calls];
    session.close();
    expect(loadPictures.mock.calls[0]?.[1].aborted).toBe(true);
    rejectLoad(new Error('Picture unavailable'));
    await running;
    expect(clipPlayer.calls).toEqual(calls);
    expect(session.getSnapshot()).toMatchObject({ screen: 'closed', round: null });
    expect(session.getSnapshot().dashes.get('libro')).toBe('pending');
    expect(answer).not.toHaveBeenCalled();
    expect(vi.getTimerCount()).toBe(0);
  });
});

describe('audio and review interactions', () => {
  it('gates real prompt completion, replays once after six seconds, and never scores silence or a tile speaker', async () => {
    vi.useFakeTimers();
    const { answer, clipPlayer, session } = rig({ n: 1, count: 4 });
    clipPlayer.outcomes.push('pending');
    const running = session.start();
    await vi.advanceTimersByTimeAsync(0);
    const { item } = current(session);
    if (item.kind !== 'hear') throw new Error('Expected hearing round');
    expect(current(session).phase).toBe('prompt');
    session.choose(item.answer);
    expect(answer).not.toHaveBeenCalled();
    const prompt = clipPlayer.calls.find((call) => call.kind === 'play');
    if (!prompt || prompt.kind !== 'play') throw new Error('Expected audio prompt');
    prompt.finish();
    await running;
    session.speaker(item.answer);
    await vi.advanceTimersByTimeAsync(0);
    const played = () => clipPlayer.calls.filter((call) => call.kind === 'play');
    expect(played()).toHaveLength(2);
    expect(answer).not.toHaveBeenCalled();
    await vi.advanceTimersByTimeAsync(6_000);
    expect(played()).toHaveLength(3);
    await vi.advanceTimersByTimeAsync(20_000);
    expect(played()).toHaveLength(3);
    expect(current(session).phase).toBe('answering');
    expect(answer).not.toHaveBeenCalled();
    session.choose(item.answer);
    expect(answer).toHaveBeenCalledTimes(1);
    session.close();
    expect(vi.getTimerCount()).toBe(0);
  });

  it('keeps muted recordings playable and does not cut off an active prompt on mute', async () => {
    const { session, clipPlayer, answer } = rig({ count: 2 });
    clipPlayer.outcomes.push('pending');
    const running = session.start();
    await vi.waitFor(() => { expect(current(session).phase).toBe('prompt'); });
    const play = clipPlayer.calls.find((call) => call.kind === 'play');
    if (!play || play.kind !== 'play') throw new Error('Expected a pending recording');
    session.toggleSound();
    expect(clipPlayer.muted).toBe(true);
    play.finish();
    await running;
    correct(session);
    session.next();
    await open(session);
    correct(session);
    session.next();
    expect(session.getSnapshot().summary).toHaveLength(2);
    expect(answer).toHaveBeenCalledTimes(2);
    session.close();
  });

  it('cancels an in-flight prompt and records only the active session’s minutes', async () => {
    vi.useFakeTimers();
    const { answer, clock, clipPlayer, minutes, session } = rig({ count: 1 });
    clipPlayer.outcomes.push('pending');
    const running = session.start();
    await vi.advanceTimersByTimeAsync(0);
    expect(current(session).phase).toBe('prompt');
    clock.advance(6_000);
    session.close();
    await running;
    await vi.advanceTimersByTimeAsync(0);
    expect(clipPlayer.calls).toContainEqual({ kind: 'stop' });
    expect(session.getSnapshot().screen).toBe('closed');
    expect(answer).not.toHaveBeenCalled();
    expect(minutes.mock.calls).toEqual([[0.1]]);
    expect(vi.getTimerCount()).toBe(0);
  });

  it.each([0, 1, 2])('plays bonus rotation index %i and writes no Ear for the bonus', async (kind) => {
    const { session, answer, speechListener } = rig({ kind });
    await session.start();
    for (let i = 0; i < 3; i++) {
      await open(session);
      correct(session);
      session.next();
    }
    const { item, target } = await open(session);
    expect(item.kind).toBe(['build', 'match', 'say'][kind]);
    if (item.kind === 'build') {
      expect(item.pool.length - item.order.length).toBe(2);
      const decoy = item.pool.findIndex((word) => !item.order.includes(word));
      session.choose(decoy);
      expect(current(session).placed).toEqual([]);
      expect(current(session).flash).toBe(decoy);
      correct(session);
    } else if (item.kind === 'match') {
      session.speaker(0);
      const wrong = item.order.findIndex((sound) => sound !== 0);
      session.choose(wrong);
      expect(current(session).flash).toBe(wrong);
      expect(current(session).matched).toEqual([]);
      correct(session);
      expect(current(session).matched).toHaveLength(4);
    } else if (item.kind === 'say') {
      if (!target) throw new Error('Expected word open for speaking');
      speechListener.outcomes.push(heard([`¡${target.word.toUpperCase()}!`]));
      await session.speak();
      expect(answer.mock.calls.at(-1)).toEqual([target.recordKey, 'mouth', { ok: true, ms: 240, intro: false }]);
    }
    expect(current(session).phase).toBe('reveal');
    expect(answer.mock.calls.filter(([, skill]) => skill === 'ear')).toHaveLength(3);
    expect([...session.getSnapshot().dashes.values()].filter((mark) => mark === 'right')).toHaveLength(3);
    session.close();
  });

  it('allows a dedicated Where item to correct a wrong choice without any grade', async () => {
    const { answer, session } = rig({
      override: { selectBonus: (planner, targets) => {
        const target = targets[0];
        return target ? planner.whereItem(target, 2) : null;
      } },
    });
    await session.start();
    for (let i = 0; i < 3; i++) {
      await open(session);
      correct(session);
      session.next();
    }
    const { item } = await open(session);
    if (item.kind !== 'where') throw new Error('Expected dedicated Where round');
    expect(item.choices).toHaveLength(2);
    session.choose(1 - item.answer);
    expect(current(session).phase).toBe('correcting');
    correct(session);
    expect(current(session).phase).toBe('reveal');
    expect(answer).toHaveBeenCalledTimes(3);
    session.close();
  });
});

describe('speech writes', () => {
  async function atSpeech() {
    const host = rig({ kind: 2 });
    await host.session.start();
    for (let i = 0; i < 3; i++) {
      await open(host.session);
      correct(host.session);
      host.session.next();
    }
    const { item, target } = await open(host.session);
    if (item.kind !== 'say' || !target) throw new Error('No speaking target');
    return { ...host, target };
  }

  it('requires two clear wrong whole-word captures before a Mouth miss', async () => {
    const { answer, session, speechListener, target, progress } = await atSpeech();
    speechListener.outcomes.push(heard([`${target.word}zzz`]), heard(['different']));
    await session.speak();
    expect(current(session).speechResult).toBe('notYet');
    expect(answer.mock.calls.filter(([, skill]) => skill === 'mouth')).toEqual([]);
    await session.speak();
    expect(answer.mock.calls.filter(([, skill]) => skill === 'mouth')).toEqual([
      [target.recordKey, 'mouth', { ok: false, intro: false, ms: 240 }],
    ]);
    expect(progress.word(target.recordKey)?.mouth.fallos).toBe(1);
    session.close();
  });

  it.each([heard([]), heard(['…']), heard(['different'], 'no-speech'),
    { ...heard(['different']), confidence: 0.49 }, { ...heard(['different']), confidence: Number.NaN }])(
    'does not penalize an unclear or errored capture paired with a clear miss $alternatives',
    async (unclear) => {
      const { answer, session, speechListener } = await atSpeech();
      speechListener.outcomes.push(heard(['different']), unclear);
      await session.speak();
      await session.speak();
      expect(current(session).phase).toBe('reveal');
      expect(answer.mock.calls.filter(([, skill]) => skill === 'mouth')).toEqual([]);
      session.close();
    },
  );

  it.each(['skip', 'close'])('cancels a pending capture on %s and ignores late transcripts', async (action) => {
    const { answer, session, speechListener, target } = await atSpeech();
    speechListener.outcomes.push('pending');
    const pending = session.speak();
    await vi.waitFor(() => { expect(speechListener.calls).toHaveLength(1); });
    const capture = speechListener.calls[0];
    capture?.endSpeech();
    await vi.waitFor(() => { expect(current(session).phase).toBe('thinking'); });
    if (action === 'skip') session.skipSpeech();
    else session.close();
    capture?.finish(heard([target.word]));
    await pending;
    expect(answer.mock.calls.map(([, skill]) => skill)).toEqual(['ear', 'ear', 'ear']);
    session.close();
  });
});

it('caps returns at five, with one Ear grade per planned word and no bonus dash', async () => {
  const { answer, session } = rig({ count: 10, override: { selectBonus: () => null } });
  await session.start();
  let returns = 0;
  let asked = 0;
  for (;;) {
    await vi.waitFor(() => {
      const snapshot = session.getSnapshot();
      expect(snapshot.screen === 'end' || snapshot.round?.phase === 'answering').toBe(true);
    });
    if (session.getSnapshot().screen === 'end') break;
    const { item, again } = current(session);
    if (item.kind !== 'cual' && item.kind !== 'hear' && item.kind !== 'meaning') throw new Error('Expected scored round');
    if (again) returns++;
    else asked++;
    session.choose((item.answer + 1) % item.choices.length);
    correct(session);
    session.next();
  }
  expect(asked).toBe(10);
  expect(returns).toBe(5);
  expect(answer).toHaveBeenCalledTimes(10);
  expect([...session.getSnapshot().dashes.values()]).toEqual(Array.from({ length: 10 }, () => 'wrong'));
  session.close();
});

it('adds a newly due word mid-review, with written meaning when there is no phone voice', async () => {
  const { answer, progress, session } = rig({ count: 2 });
  await session.start();
  progress.addAddedWord(makeAddedWord({ word: 'Lápiz', meaning: 'pencil', addedAt: START }));
  await vi.waitFor(() => { expect(session.getSnapshot().plan.entries.map(({ target }) => target.word)).toContain('Lápiz'); });
  correct(session);
  session.next();
  await open(session);
  correct(session);
  session.next();
  const { item } = await open(session);
  expect(item).toMatchObject({ kind: 'meaning', word: 'Lápiz', writtenOnly: true });
  correct(session);
  expect(answer.mock.calls.at(-1)).toEqual(['lápiz', 'ear', { ok: true, ms: 0, intro: false }]);
  expect(progress.due('ear')).not.toContain('lápiz');
  session.close();
});
