// @vitest-environment jsdom
import { ALLOW_ALL_ENTITLEMENTS, Mulberry32, SPANISH, type AppRoute, type Language, type SpeechResult, type TownSnapshot } from '@coqui/contracts';
import { PalabrasStore } from '@coqui/progress';
import { createFakeHost } from '@coqui/testing';
import type { ComponentType } from 'react';
import { CoquiProvider, type CoquiServices } from '@coqui/wiring';
import { readFileSync } from 'node:fs';
import { act, cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, expect, test, vi } from 'vitest';
import { Picture } from '../src/components.tsx';
import { examPaper, freshExam, withExamPaper } from '../src/exam-session.ts';
import { createCheckModule, type CheckModuleOptions, type CheckRoute } from '../src/index.ts';
import { fields, paperFor, string } from '../src/models.ts';
import { StartScreen } from '../src/start-screen.tsx';
import { sieleResult } from '../src/objective.ts';
import { CheckStore, placementStage } from '../src/store.ts';
import { copy, examCopy, timeText } from '../src/wording.ts';
import './dialog.ts';
import { course, examForm, levelForm, levelSound, loadedExam, strongExamAnswers } from './forms.ts';

const disposers: (() => void)[] = [];
afterEach(() => {
  cleanup();
  disposers.splice(0).forEach((dispose) => { dispose(); });
  vi.useRealTimers();
});

function never(): never {
  throw new Error('Unexpected host service call.');
}

function host(language: Language = SPANISH) {
  const fake = createFakeHost();
  fake.clock.set(10000);
  const progress = new PalabrasStore(fake.keyValueStore, fake.clock, { language });
  disposers.push(() => { progress.dispose(); });
  const navigator = { go: vi.fn(), back: vi.fn() };
  const services: CoquiServices = {
    ...fake, language, progressStore: progress, courseCatalog: course(), rng: new Mulberry32(37),
    appNavigator: navigator, entitlements: ALLOW_ALL_ENTITLEMENTS,
    wordDictionary: { languageCode: language.code, lookup: () => Promise.resolve([]) },
    townEngine: {
      changes: { subscribe: () => () => undefined },
      get state(): TownSnapshot { return never(); },
      dispatch: never, exportSave: never, loadSave: never,
    },
    haptics: { tick: vi.fn(), unlock: vi.fn() },
    appInfo: { build: 'test', isWeb: true, isIos: false, isAndroid: false, installed: false, callsAllowed: false },
    externalUrlOpener: () => Promise.resolve(false),
    bookFileStore: { writeBook: never, readBook: () => Promise.resolve(null), deleteBook: () => Promise.resolve() },
  };
  return { ...fake, navigator, progress, services };
}

const levelRoute = { type: 'levelCheckRoute' } as const;
const stageRoute = { type: 'stageExamRoute', stage: 'a1' } as const;

async function mount(hosted: ReturnType<typeof host>, route: CheckRoute, options: CheckModuleOptions = {}) {
  const module = createCheckModule({
    levelCheck: levelForm, stageExam: examForm, levelSoundTestClipId: levelSound,
    ...(loadedExam.soundTestClipId === null ? {} : { stageSoundTestClipId: loadedExam.soundTestClipId }),
    storage: hosted.keyValueStore, pictureUrl: (path) => `/pictures/${path}`, ...options,
  });
  const { Screen } = await module.load();
  return render(<CoquiProvider services={hosted.services}><Screen route={route} /></CoquiProvider>);
}

function press(name: string) {
  fireEvent.click(screen.getByRole('button', { name }));
}
/** The card of a skill on the level start page. */
function card(skill: string) {
  fireEvent.click(screen.getByRole('button', { name: new RegExp(`^${skill},`, 'u') }));
}

function confirm(name: string) {
  fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name }));
}
async function flush() {
  await act(async () => { await Promise.resolve(); });
}
async function tick(hosted: ReturnType<typeof host>, ms: number) {
  hosted.clock.advance(ms);
  await act(async () => { await vi.advanceTimersByTimeAsync(ms); });
}
function heard(text: string): SpeechResult {
  return { alternatives: [text], confidence: 0.9, error: null, msToSound: 10 };
}

test('a picture failure keeps its description and size, and every new resolved URL can load', () => {
  let src: string | null = '/first.webp';
  const resolve = vi.fn(() => src);
  const picture = () => <Picture path=" prompt.webp " resolve={resolve} description="A street" size={160} />;
  const view = render(picture());
  const rendered = () => screen.getByRole('img', { name: 'A street' });
  const image = (url: string) => {
    expect(rendered()).toBeInstanceOf(HTMLImageElement);
    expect(rendered().getAttribute('src')).toBe(url);
  };
  const fallback = () => {
    expect(rendered().classList.contains('check-picture--missing')).toBe(true);
    expect(rendered().style.getPropertyValue('--check-picture')).toBe('160px');
    expect(rendered().textContent).toBe(examCopy.pictureNotLoaded);
  };

  expect(resolve).toHaveBeenCalledWith('prompt.webp');
  image('/first.webp');
  fireEvent.error(rendered());
  fallback();
  view.rerender(picture());
  fallback();
  src = '/second.webp';
  view.rerender(picture());
  image('/second.webp');
  fireEvent.error(rendered());
  src = '/first.webp';
  view.rerender(picture());
  image('/first.webp');
  src = null;
  view.rerender(picture());
  fallback();
});

test('owns placement and A1 addresses with full chrome, and shows unavailable for a missing or other-language form', async () => {
  // The shell currently passes AppRoute. The same Screen also accepts the local exam route.
  const module = createCheckModule() satisfies {
    readonly id: string;
    owns(route: AppRoute): boolean;
    load(): Promise<{ readonly Screen: ComponentType<{ readonly route: AppRoute }> }>;
    readonly chrome?: 'tabBar' | 'full';
  };
  expect(module.chrome).toBe('full');
  expect(module.owns(levelRoute)).toBe(true);
  expect(module.owns(stageRoute)).toBe(true);
  expect(module.owns({ type: 'tabRoute', tab: 'me' })).toBe(false);
  const other = host({ ...SPANISH, code: 'fr' });
  const view = await mount(other, levelRoute);
  expect(screen.getByText(copy.testNotReady)).toBeTruthy();
  press(copy.back);
  expect(other.navigator.back).toHaveBeenCalledTimes(1);
  view.unmount();
  await mount(host(), stageRoute, { stageExam: null });
  expect(screen.getByText(examCopy.notReady('A1'))).toBeTruthy();
});

test('does not start a timed sitting when even one required recording is missing', async () => {
  const hosted = host();
  const missing = loadedExam.requiredClipIds.at(-1);
  if (missing === undefined) throw new Error('Missing exam clip references.');
  await mount(hosted, stageRoute, { stageExam: { ...loadedExam, missingRecordedClipIds: [missing] } });
  expect(screen.getByText(examCopy.notReady('A1'))).toBeTruthy();
  expect(screen.queryByRole('button', { name: examCopy.startPaper('Reading') })).toBeNull();
  expect(hosted.progress.stageExamResults).toHaveLength(0);
});

test('resumes a Flutter sitting from the canonical feature_check storage space through wiring', async () => {
  const hosted = host();
  const store = hosted.keyValueStore;
  const name = `stage_exam_session_${examForm.id}`;
  const saved = freshExam(examForm, hosted.clock.nowMs());
  await store.write(name, JSON.stringify(withExamPaper(saved, 'reading', {
    ...examPaper(saved, 'reading'), startedAtMs: hosted.clock.nowMs(), pageIndex: 1,
  })));
  const storageSpace = vi.fn((space: string) => {
    if (space !== 'feature_check') throw new Error('Wrong assessment namespace.');
    return store;
  });
  const { Screen } = await createCheckModule({
    stageExam: { ...loadedExam, missingRecordedClipIds: [] },
  }).load();
  render(<CoquiProvider services={{ ...hosted.services, storageSpace }}><Screen route={stageRoute} /></CoquiProvider>);
  expect(storageSpace).toHaveBeenCalledWith('feature_check');
  press(examCopy.continuePaper('Reading'));
  expect(screen.getByText(copy.questionOf(1, 5))).toBeTruthy();
});

test('resumes the real reading question and the seed, then scores an incomplete task against all 38 points', async () => {
  const hosted = host();
  const view = await mount(hosted, levelRoute);
  card('Reading');
  const task = paperFor(levelForm, 'reading').tasks[0];
  const first = task?.items[0];
  const choice = first?.options.find(({ id }) => id === first.answerKey.correctOptionId);
  if (first === undefined || choice?.text === undefined) throw new Error('Missing reading options.');
  expect(screen.getByText(first.prompt)).toBeTruthy();
  fireEvent.click(screen.getByText(choice.text));
  press(copy.next);
  press(copy.leaveTheTest);
  confirm(copy.leaveForNow);
  const saved = hosted.progress.skillCheckInProgress('reading');
  expect(saved?.itemIndex).toBe(1);
  expect(saved?.answers[first.id]).toBe(choice.id);
  expect(typeof saved?.answers['_check_seed']).toBe('number');
  view.unmount();
  await mount(hosted, levelRoute);
  press(copy.continueSkill('reading'));
  expect(screen.getByText(copy.questionOf(2, 5))).toBeTruthy();
  while (screen.queryByRole('button', { name: copy.finishTask }) === null) press(copy.next);
  press(copy.finishTask);
  confirm(copy.finishTask);
  expect(screen.getByText(copy.stoppedEarlyBody)).toBeTruthy();
  expect(hosted.progress.skillCheckResult('reading')?.points).toBe(7);
  expect(hosted.progress.skillCheckInProgress('reading')).toBeNull();
});

test('keeps independent writing drafts and stores chosen material and accents', async () => {
  const hosted = host();
  await mount(hosted, levelRoute);
  card('Writing');
  const first = paperFor(levelForm, 'writing').tasks[0]?.items[0];
  if (first === undefined) throw new Error('Missing writing item.');
  fireEvent.change(screen.getByRole('textbox', { name: first.prompt }), { target: { value: 'Hola' } });
  const editor = screen.getByRole<HTMLTextAreaElement>('textbox', { name: first.prompt });
  expect(editor.rows).toBe(8);
  editor.setSelectionRange(4, 4);
  press(copy.typeCharacter('ñ'));
  expect(editor.value).toBe('Holañ');
  press(copy.goToTask(2));
  expect(document.activeElement).toBe(screen.getByRole('heading', { name: copy.taskOf(2, 2) }));
  fireEvent.click(screen.getByRole('button', { name: /^Option 2/u }));
  const second = paperFor(levelForm, 'writing').tasks[1];
  const item = second?.items[0];
  if (item === undefined) throw new Error('Missing writing item.');
  fireEvent.change(screen.getByRole('textbox', { name: item.prompt }), { target: { value: 'Elijo este tema.' } });
  fireEvent.click(screen.getByRole('tab', { name: copy.taskLabel(1) }));
  expect(document.activeElement).toBe(screen.getByRole('tab', { name: copy.taskLabel(1) }));
  expect(screen.getByRole<HTMLTextAreaElement>('textbox', { name: first.prompt }).value).toBe('Holañ');
  const saved = hosted.progress.skillCheckInProgress('writing');
  expect(saved?.answers[item.id]).toBe('Elijo este tema.');
  expect(fields(saved?.answers['_check_writing_choices'])[second?.id ?? '']).toBe(second?.passages[1]?.id);
});

test('Writing task tabs keep focus, selection and one tab stop through every keyboard remount', async () => {
  await mount(host(), levelRoute);
  card('Writing');

  const taskTab = (task: number) => screen.getByRole('tab', { name: copy.taskLabel(task) });
  const assertTab = (task: number) => {
    const selected = taskTab(task);
    expect(document.activeElement).toBe(selected);
    expect(screen.getAllByRole('tab', { selected: true })).toEqual([selected]);
    expect(screen.getAllByRole('tab').filter((tab) => tab.tabIndex === 0)).toEqual([selected]);
    expect(taskTab(task === 1 ? 2 : 1).tabIndex).toBe(-1);
    expect(screen.getByRole('heading', { name: copy.taskOf(task, 2) })).toBeTruthy();
  };
  taskTab(1).focus();
  assertTab(1);
  for (const [key, task] of [
    ['ArrowLeft', 2], ['ArrowLeft', 1], ['End', 2], ['Home', 1],
    ['ArrowRight', 2], ['ArrowRight', 1], ['End', 2], ['Home', 1],
  ] as const) {
    const previous = screen.getByRole('tab', { selected: true });
    expect(fireEvent.keyDown(previous, { key })).toBe(false);
    expect(previous.isConnected).toBe(false);
    assertTab(task);
  }
  press(copy.goToTask(2));
  expect(document.activeElement).toBe(screen.getByRole('heading', { name: copy.taskOf(2, 2) }));
});

test.each(['absent', 'preload', 'play'] as const)('loops a tone for a %s sample failure and cancels it on Start', async (reason) => {
  vi.useFakeTimers();
  const hosted = host();
  if (reason === 'preload') hosted.clipPlayer.missingClips.add(levelSound);
  if (reason === 'play') hosted.clipPlayer.outcomes.push(false, false);
  const { Screen } = await createCheckModule({
    levelCheck: levelForm, ...(reason === 'absent' ? {} : { levelSoundTestClipId: levelSound }),
  }).load();
  render(<CoquiProvider services={hosted.services}><Screen route={levelRoute} /></CoquiProvider>);
  card('Listening');
  await flush();
  const tones = () => hosted.clipPlayer.calls.filter((call) => call.kind === 'tone');
  expect(tones()).toEqual([{ kind: 'tone', hz: 440, options: { dur: 0.25 } }]);
  await tick(hosted, 1500);
  expect(tones()).toHaveLength(2);
  press(copy.canHearStart);
  await tick(hosted, 1500);
  expect(tones()).toHaveLength(2);
  expect(hosted.progress.skillCheckInProgress('listening')).not.toBeNull();
});

test('a pending sound sample cannot block the microphone check or count as speech', async () => {
  const hosted = host();
  hosted.clipPlayer.outcomes.push('pending');
  await mount(hosted, levelRoute);
  card('Speaking');
  await flush();
  press(copy.continueSpeaking);
  expect(hosted.clipPlayer.calls.some(({ kind }) => kind === 'stop')).toBe(true);
  expect(screen.queryByRole('button', { name: copy.startSpeaking })).toBeNull();
  expect(hosted.progress.skillCheckInProgress('speaking')).toBeNull();
});

test('a missing sound-test recording alone does not block the DELE sitting', async () => {
  const hosted = host();
  const sound = loadedExam.soundTestClipId;
  if (sound === null) throw new Error('Missing exam sound reference.');
  hosted.clipPlayer.missingClips.add(sound);
  const session = freshExam(examForm, 0);
  new CheckStore(hosted.progress, hosted.keyValueStore, 'es').saveExamSession(
    withExamPaper(session, 'reading', { ...examPaper(session, 'reading'), startedAtMs: 0, finishedAtMs: 1000 }),
  );
  await mount(hosted, stageRoute, { stageExam: { ...loadedExam, missingRecordedClipIds: [sound] } });
  press(examCopy.startPaper('Listening'));
  await flush();
  expect(hosted.clipPlayer.calls).toContainEqual({ kind: 'tone', hz: 440, options: { dur: 0.25 } });
  press(copy.canHearStart);
  await flush();
  expect(screen.getByText(copy.exampleLabel.toUpperCase())).toBeTruthy();
});

test('unlocks listening from a click, retries failure, saves two plays and ignores an unmounted turn', async () => {
  vi.useFakeTimers();
  const hosted = host();
  const view = await mount(hosted, levelRoute);
  card('Listening');
  expect(hosted.clipPlayer.calls[0]?.kind).toBe('unlock');
  await flush();
  press(copy.canHearStart);
  await flush();
  const task = paperFor(levelForm, 'listening').tasks[0];
  if (task?.clipId === undefined) throw new Error('Missing listening recording.');
  hosted.clipPlayer.outcomes.push(false);
  await tick(hosted, 2000);
  expect(screen.getByText(copy.audioFailedTitle)).toBeTruthy();
  expect(fields(hosted.progress.skillCheckInProgress('listening')?.answers['_check_audio_plays'])[task.id]).toBeUndefined();
  press(copy.audioTryAgain);
  await flush();
  await tick(hosted, 2000);
  expect(fields(hosted.progress.skillCheckInProgress('listening')?.answers['_check_audio_plays'])[task.id]).toBe(1);
  hosted.clipPlayer.outcomes.push('pending');
  await tick(hosted, 3000);
  const pending = hosted.clipPlayer.calls.findLast((call) => call.kind === 'play');
  view.unmount();
  if (pending?.kind === 'play') pending.finish();
  await flush();
  expect(hosted.clipPlayer.calls.some(({ kind }) => kind === 'stop')).toBe(true);
  expect(fields(hosted.progress.skillCheckInProgress('listening')?.answers['_check_audio_plays'])[task.id]).toBe(1);
  await mount(hosted, levelRoute);
  press(copy.continueSkill('listening'));
  await flush();
  await tick(hosted, 3000);
  expect(fields(hosted.progress.skillCheckInProgress('listening')?.answers['_check_audio_plays'])[task.id]).toBe(2);
  expect(screen.getByText(copy.endOfRecording)).toBeTruthy();
});

test('requires actual mic input, cancels on timeout, and ignores a recognizer callback from the previous step', async () => {
  vi.useFakeTimers();
  const hosted = host();
  await mount(hosted, levelRoute);
  card('Speaking');
  await flush();
  await flush();
  expect(screen.getByText(copy.speakingTestStatusNothing)).toBeTruthy();
  expect(screen.queryByRole('button', { name: copy.startSpeaking })).toBeNull();
  hosted.speechListener.outcomes.push(heard('Buenas tardes.'));
  press(copy.recordTestAgain);
  await flush();
  press(copy.startSpeaking);
  await flush();
  hosted.speechListener.outcomes.push('pending');
  press(copy.answerNow);
  await flush();
  const active = hosted.speechListener.calls.at(-1);
  if (active === undefined) throw new Error('The recognizer did not start.');
  hosted.clock.advance(paperFor(levelForm, 'speaking').timeLimitSeconds * 1000);
  await tick(hosted, 1000);
  active.finish(heard('Una respuesta que llegó después del tiempo.'));
  await flush();
  expect(screen.getByText(examCopy.timeIsUpShort)).toBeTruthy();
  expect(screen.getByText(copy.timedOut)).toBeTruthy();
  expect(screen.queryByText(copy.finishedAllBody)).toBeNull();
  expect(hosted.progress.skillCheckResult('speaking')?.points).toBe(0);
  expect((await active.result).error).toBe('aborted');
});

test('runs a DELE sitting in paper order, shows the picture example, and persists failed cooldown', async () => {
  vi.useFakeTimers();
  const hosted = host();
  await mount(hosted, stageRoute);
  press(examCopy.startPaper('Reading'));
  expect(screen.getByText(copy.exampleLabel.toUpperCase())).toBeTruthy();
  hosted.clock.advance(paperFor(examForm, 'reading').timeLimitSeconds * 1000);
  await tick(hosted, 1000);
  press(examCopy.nextPaper('Listening'));
  await flush();
  press(copy.canHearStart);
  await flush();
  expect(screen.getByRole('img')).toBeTruthy();
  hosted.clock.advance(paperFor(examForm, 'listening').timeLimitSeconds * 1000);
  await tick(hosted, 1000);
  press(examCopy.nextPaper('Writing'));
  while (screen.queryByRole('button', { name: examCopy.finishPaper }) === null) press(examCopy.nextTask);
  press(examCopy.finishPaper);
  confirm(examCopy.finishPaper);
  hosted.speechListener.outcomes.push(heard('Buenas tardes.'));
  press(examCopy.nextPaper('Speaking'));
  await flush();
  await flush();
  press(copy.continueLabel);
  expect(screen.getByRole('heading', { name: /^Prepare/u })).toBeTruthy();
  hosted.clock.advance((paperFor(examForm, 'speaking').prepSeconds + paperFor(examForm, 'speaking').timeLimitSeconds) * 1000);
  await tick(hosted, 1000);
  press(copy.seeYourResults);
  expect(screen.getByRole('heading', { name: examCopy.notYet })).toBeTruthy();
  expect(screen.getByText(examCopy.retakeIn(7))).toBeTruthy();
  expect(hosted.progress.stageExamResults).toHaveLength(1);
  expect(hosted.progress.a1Done).toBe(false);
  // Practise rows: fewest points first, ties in paper order, each opening its own place.
  const rows = screen.getAllByRole('button', { name: /^(Reading|Listening|Writing|Speaking): [\d.]+ of \d+$/u });
  const points = rows.map((row) => Number(/: ([\d.]+) of/u.exec(row.getAttribute('aria-label') ?? '')?.[1]));
  expect(points).toEqual([...points].sort((a, b) => a - b));
  const order = ['Reading', 'Listening', 'Writing', 'Speaking'];
  const names = rows.map((row) => order.indexOf((row.getAttribute('aria-label') ?? '').split(':')[0] ?? ''));
  names.forEach((rank, i) => { if (i > 0 && points[i] === points[i - 1]) expect(rank).toBeGreaterThan(names[i - 1] ?? -1); });
  const routes: Record<string, unknown> = {
    Reading: { type: 'tabRoute', tab: 'library' }, Listening: { type: 'tabRoute', tab: 'library' },
    Writing: { type: 'reviewRoute', practice: false }, Speaking: { type: 'tabRoute', tab: 'speak' },
  };
  for (const row of rows) {
    fireEvent.click(row);
    expect(hosted.navigator.go).toHaveBeenCalledWith(routes[(row.getAttribute('aria-label') ?? '').split(':')[0] ?? '']);
  }
});

test('resumes the last speaking answer in a real DELE sitting and opens A2 on a pass', async () => {
  vi.useFakeTimers();
  const hosted = host();
  const checkStore = new CheckStore(hosted.progress, hosted.keyValueStore, 'es');
  const now = hosted.clock.nowMs();
  const answers = strongExamAnswers();
  const fresh = freshExam(examForm, now);
  let saved = fresh;
  for (const skill of ['reading', 'listening', 'writing'] as const) {
    saved = withExamPaper(saved, skill, { ...examPaper(saved, skill), startedAtMs: now, finishedAtMs: now, answers: answers[skill] });
  }
  const speaking = paperFor(examForm, 'speaking');
  const followUp = speaking.tasks[2]?.items[1];
  if (followUp === undefined) throw new Error('Missing exam follow-up.');
  const transcript = string(answers.speaking[followUp.id]);
  hosted.speechListener.outcomes.push(heard(transcript));
  const prior = { ...answers.speaking };
  Reflect.deleteProperty(prior, followUp.id);
  saved = withExamPaper(saved, 'speaking', {
    ...examPaper(saved, 'speaking'), startedAtMs: now, taskIndex: 2, stepIndex: 1, answers: prior,
  });
  checkStore.saveExamSession(saved);
  await mount(hosted, stageRoute);
  press(examCopy.continuePaper('Speaking'));
  await flush();
  expect(screen.getByText(followUp.prompt)).toBeTruthy();
  expect(screen.getByText(transcript)).toBeTruthy();
  press(copy.finishAnswer);
  press(copy.seeYourResults);
  expect(screen.getByRole('heading', { name: examCopy.youPassed('A1') })).toBeTruthy();
  expect(hosted.progress.a1Done).toBe(true);
  expect(hosted.progress.cefrLevel).toBe('A2');
  expect(hosted.progress.stageExamResults).toHaveLength(1);
  press(examCopy.startStage('A2'));
  expect(hosted.navigator.go).toHaveBeenCalledWith({ type: 'tabRoute', tab: 'town' });
});


async function pendingPlacement() {
  const hosted = host();
  const paper = paperFor(levelForm, 'speaking');
  const item = paper.tasks[0]?.items[0];
  if (item === undefined) throw new Error('Missing first speaking item.');
  hosted.progress.saveSkillCheckInProgress({
    skill: 'speaking', testId: levelForm.id, taskIndex: 0, itemIndex: 1, elapsedSeconds: 0,
    answers: { _check_speaking_step: 1 }, startedAtMs: 0, updatedAtMs: 0,
  });
  hosted.speechListener.outcomes.push('pending');
  const view = await mount(hosted, levelRoute);
  press(copy.continueSkill('speaking'));
  await flush();
  const turn = hosted.speechListener.calls.at(-1);
  if (turn === undefined) throw new Error('No placement capture.');
  return { hosted, item, turn, view };
}

test('saves the final placement words and confidence before advancing after the answer timer', async () => {
  vi.useFakeTimers();
  const { hosted, item, turn } = await pendingPlacement();
  await tick(hosted, turn.options.limitMs);
  expect(screen.getByText(copy.recordingYourAnswer)).toBeTruthy();
  expect(hosted.progress.skillCheckInProgress('speaking')?.itemIndex).toBe(1);
  await tick(hosted, 2100);
  const transcript = 'Mi casa está cerca de la plaza.';
  turn.finish(heard(transcript));
  await flush();
  const checkpoint = hosted.progress.skillCheckInProgress('speaking');
  expect(checkpoint?.answers[item.id]).toBe(transcript);
  expect(fields(checkpoint?.answers['_check_speaking_confidences'])[item.id]).toBe(0.9);
  expect(checkpoint?.itemIndex).toBe(2);
  expect(hosted.speechListener.calls).toHaveLength(1);
});

test.each([null, 'network'] as const)('manual placement completion waits for words and confidence (error %s)', async (error) => {
  vi.useFakeTimers();
  const { hosted, item, turn } = await pendingPlacement();
  press(copy.finishAnswer);
  await tick(hosted, 1100);
  expect(screen.getByText(copy.recordingYourAnswer)).toBeTruthy();
  expect(hosted.progress.skillCheckInProgress('speaking')?.itemIndex).toBe(1);
  const words = 'Voy a la escuela.';
  turn.finish({ ...heard(words), error });
  await flush();
  const checkpoint = hosted.progress.skillCheckInProgress('speaking');
  expect(checkpoint?.answers[item.id]).toBe(words);
  expect(fields(checkpoint?.answers['_check_speaking_confidences'])[item.id]).toBe(0.9);
  expect(checkpoint?.itemIndex).toBe(2);
  expect(hosted.speechListener.calls).toHaveLength(1);
});

test('a fatal placement capture failure interrupts manual completion and reopens the mic gate', async () => {
  vi.useFakeTimers();
  const { hosted, item, turn } = await pendingPlacement();
  press(copy.finishAnswer);
  turn.finish({ ...heard('No guardar.'), error: 'not-allowed' });
  await flush();
  const checkpoint = hosted.progress.skillCheckInProgress('speaking');
  expect(checkpoint?.answers[item.id]).toBeUndefined();
  expect(checkpoint?.itemIndex).toBe(1);
  expect(screen.getByRole('heading', { level: 2, name: copy.speakingMicTestTitle })).toBeTruthy();
});

test('bounds a stalled response and ignores speech after the grace period', async () => {
  vi.useFakeTimers();
  const { hosted, item, turn } = await pendingPlacement();
  await tick(hosted, turn.options.limitMs);
  await tick(hosted, 3001);
  expect((await turn.result).error).toBe('aborted');
  turn.finish(heard('Demasiado tarde.'));
  await flush();
  const checkpoint = hosted.progress.skillCheckInProgress('speaking');
  expect(checkpoint?.answers[item.id]).toBeUndefined();
  expect(checkpoint?.itemIndex).toBe(2);
});

test('leaving during the final wait still cancels the turn and prevents advancing', async () => {
  vi.useFakeTimers();
  const { hosted, item, turn, view } = await pendingPlacement();
  await tick(hosted, turn.options.limitMs);
  view.unmount();
  turn.finish(heard('Esta respuesta ya no cuenta.'));
  await flush();
  const checkpoint = hosted.progress.skillCheckInProgress('speaking');
  expect(checkpoint?.answers[item.id]).toBeUndefined();
  expect(checkpoint?.itemIndex).toBe(1);
  expect((await turn.result).error).toBe('aborted');
});

test.each(['answer', 'paper', 'manual', 'manual-network'] as const)('collects the last DELE turn once before advancing (%s)', async (deadline) => {
  const manual = deadline === 'manual' || deadline === 'manual-network';
  vi.useFakeTimers();
  const hosted = host();
  const store = new CheckStore(hosted.progress, hosted.keyValueStore, 'es');
  const paper = paperFor(examForm, 'speaking');
  const task = paper.tasks[0];
  const item = task?.items[0];
  const words = item?.answerKey.sampleAnswers[0];
  if (task?.responseSeconds === undefined || item === undefined || words === undefined) throw new Error('Missing DELE speaking item.');
  const duration = 4000;
  const paperElapsed = deadline === 'paper' ? paper.timeLimitSeconds * 1000 - duration : 0;
  const start = hosted.clock.nowMs() - paperElapsed;
  let session = freshExam(examForm, start);
  for (const skill of ['reading', 'listening', 'writing'] as const) {
    session = withExamPaper(session, skill, { ...examPaper(session, skill), startedAtMs: start, finishedAtMs: start });
  }
  session = withExamPaper(session, 'speaking', {
    ...examPaper(session, 'speaking'), startedAtMs: start, elapsedMs: paperElapsed,
    answers: manual ? { [item.id]: 'Hola.' } : {},
    spentMs: { [item.id]: task.responseSeconds * 1000 - duration },
  });
  store.saveExamSession(session);
  hosted.speechListener.outcomes.push('pending', 'pending');
  await mount(hosted, stageRoute);
  press(examCopy.continuePaper('Speaking'));
  await flush();
  const turn = hosted.speechListener.calls.at(-1);
  if (turn === undefined) throw new Error('No DELE capture.');
  expect(turn.options.limitMs).toBe(duration);
  if (manual) {
    await tick(hosted, 500);
    press(copy.finishAnswer);
  } else {
    // Let earlier interval callbacks run before the assessment clock reaches the deadline.
    await tick(hosted, duration - 1);
    await tick(hosted, 1);
  }
  await tick(hosted, 1800);
  expect(hosted.speechListener.calls).toHaveLength(1);
  expect(hosted.progress.stageExamResults).toHaveLength(0);
  turn.finish({ ...heard(words), error: deadline === 'manual-network' ? 'network' : null });
  await flush();
  if (deadline === 'paper') {
    expect(hosted.progress.stageExamResults).toHaveLength(1);
    expect(hosted.progress.stageExamResults[0]?.speaking.points).toBeGreaterThan(0);
    expect(hosted.speechListener.calls).toHaveLength(1);
  } else {
    const saved = store.examSession(examForm.id);
    if (saved === null) throw new Error('Expected the sitting to continue.');
    expect(examPaper(saved, 'speaking').answers[item.id]).toBe(manual ? `Hola. ${words}` : words);
    if (manual) expect(examPaper(saved, 'speaking').spentMs?.[item.id]).toBe(task.responseSeconds * 1000 - duration + 500);
    expect(examPaper(saved, 'speaking').taskIndex).toBe(1);
    expect(hosted.speechListener.calls).toHaveLength(2);
  }
});


type Skill = 'reading' | 'listening' | 'writing' | 'speaking';
function finish(hosted: ReturnType<typeof host>, skills: readonly Skill[], points = 130) {
  for (const skill of skills) hosted.progress.saveSkillCheckResult(sieleResult(skill, points, 1000, levelForm.id));
}
const allSkills = ['reading', 'listening', 'writing', 'speaking'] as const;

test('the start page leads a new learner to one next step and a quiet way out', async () => {
  const hosted = host();
  await mount(hosted, levelRoute);
  expect(screen.getByText(copy.theFourSkills)).toBeTruthy();
  expect(screen.queryByRole('status')).toBeNull();
  expect(screen.getByRole('button', { name: copy.startWith('reading') })).toBeTruthy();
  press(copy.skipNewToLanguage(SPANISH.englishName));
  expect(hosted.navigator.back).toHaveBeenCalledTimes(1);
});

test('the start page counts the finished skills and offers the next one', async () => {
  const hosted = host();
  finish(hosted, ['reading']);
  await mount(hosted, levelRoute);
  expect(screen.getByRole('status').textContent).toBe(copy.someDoneBanner(1, 3));
  expect(screen.getByRole('button', { name: copy.nextSkill('listening') })).toBeTruthy();
  expect(screen.queryByRole('button', { name: copy.startWith('reading') })).toBeNull();
  press(copy.notNow);
  expect(hosted.navigator.back).toHaveBeenCalledTimes(1);
  // A finished skill opens the results unless a retake was asked for.
  card('Reading');
  expect(screen.getByRole('heading', { name: copy.yourLevel })).toBeTruthy();
});

test('the start page continues the skill that is in progress before anything else', async () => {
  const hosted = host();
  finish(hosted, ['reading']);
  hosted.progress.saveSkillCheckInProgress({
    skill: 'listening', testId: levelForm.id, taskIndex: 1, itemIndex: 0, elapsedSeconds: 60, answers: {}, startedAtMs: 0, updatedAtMs: 0,
  });
  await mount(hosted, levelRoute);
  expect(screen.getByRole('status').textContent).toBe(copy.resumedBanner('listening', 2));
  expect(screen.getByRole('button', { name: copy.continueSkill('listening') })).toBeTruthy();
});

test('a skill whose test is missing opens the coming soon sheet and starts nothing', () => {
  const hosted = host();
  const partial = { ...levelForm, papers: levelForm.papers.filter(({ skill }) => skill !== 'writing') };
  const started = vi.fn();
  render(<StartScreen test={partial} languageName="Spanish" store={new CheckStore(hosted.progress, hosted.keyValueStore, 'es')}
    retakeMode={false} storageError={false} onBack={vi.fn()} onStartSkill={started} onOpenResults={vi.fn()} />);
  card('Writing');
  expect(within(screen.getByRole('dialog')).getByText(copy.skillComingSoonBody('Writing'))).toBeTruthy();
  expect(started).not.toHaveBeenCalled();
  confirm(copy.gotIt);
});

test('with all four skills done the start page offers the level, and results can start a retake', async () => {
  const hosted = host();
  finish(hosted, allSkills);
  await mount(hosted, levelRoute);
  expect(screen.getByRole('status').textContent).toBe(copy.allDoneBanner);
  expect(screen.queryByRole('button', { name: copy.notNow })).toBeNull();
  press(copy.seeYourLevel);
  const stage = (placementStage(hosted.progress.skillCheckResults) ?? 'a1').toUpperCase();
  expect(screen.getByRole('heading', { name: copy.stageTitle(stage.toLowerCase() as 'a1') })).toBeTruthy();
  expect(screen.getByRole('button', { name: copy.startInStage(stage) })).toBeTruthy();
  expect(screen.queryByRole('button', { name: copy.backToSkills })).toBeNull();
  press(copy.takeASkillAgain);
  // Retake mode: finished cards say Retake and start the test instead of opening the results.
  expect(screen.getAllByText(copy.retake)).toHaveLength(4);
  card('Reading');
  expect(screen.getByRole('button', { name: copy.leaveTheTest })).toBeTruthy();
  expect(hosted.progress.skillCheckInProgress('reading')).not.toBeNull();
});

test('leaving the results clears the retake mode, and the footer names where to go', async () => {
  const hosted = host();
  finish(hosted, allSkills);
  await mount(hosted, levelRoute);
  press(copy.seeYourLevel);
  press(copy.takeASkillAgain);
  expect(screen.getAllByText(copy.retake)).toHaveLength(4);
  press(copy.seeYourLevel);
  press(copy.backToLevelCheck);
  expect(screen.queryAllByText(copy.retake)).toHaveLength(0);
  expect(screen.getAllByText(copy.done)).toHaveLength(4);
  press(copy.seeYourLevel);
  press(copy.startInStage((placementStage(hosted.progress.skillCheckResults) ?? 'a1').toUpperCase()));
  expect(hosted.navigator.go).toHaveBeenCalledWith({ type: 'tabRoute', tab: 'map' });
});

test('results with some skills missing say so and offer only the way back to the skills', async () => {
  const hosted = host();
  finish(hosted, ['reading', 'writing']);
  await mount(hosted, levelRoute);
  card('Reading');
  expect(screen.getAllByText(/2 of 4 skills finished\./u)).toEqual([screen.getByText(copy.partialSkillsNotice(2))]);
  expect(screen.getAllByText(/Each skill has its own level on the European scale/u)).toEqual([screen.getByText(copy.fourSkillsSubtitle)]);
  expect(screen.getAllByText(copy.notFinishedYet)).toHaveLength(2);
  expect(screen.queryByRole('button', { name: copy.takeASkillAgain })).toBeNull();
  press(copy.backToSkills);
  expect(screen.getByText(copy.theFourSkills)).toBeTruthy();
});

/** A saved sitting with these papers already finished. */
function seedExam(hosted: ReturnType<typeof host>, done: readonly ('reading' | 'listening' | 'writing')[], startNext?: 'reading') {
  const checkStore = new CheckStore(hosted.progress, hosted.keyValueStore, 'es');
  const now = hosted.clock.nowMs();
  const answers = strongExamAnswers();
  let saved = freshExam(examForm, now);
  for (const skill of done) {
    saved = withExamPaper(saved, skill, { ...examPaper(saved, skill), startedAtMs: now, finishedAtMs: now, answers: answers[skill] });
  }
  if (startNext !== undefined) saved = withExamPaper(saved, startNext, { ...examPaper(saved, startNext), startedAtMs: now });
  checkStore.saveExamSession(saved);
}
const clockLabel = (ms: number) => `${copy.timeLeft} ${timeText(ms)}`;

test('the A1 writing task 2 lists all four points to include, between the text and the editor', async () => {
  const hosted = host();
  seedExam(hosted, ['reading', 'listening']);
  await mount(hosted, stageRoute);
  press(examCopy.startPaper('Writing'));
  press(examCopy.nextTask);
  const points = paperFor(examForm, 'writing').tasks[1]?.passages[0]?.points ?? [];
  expect(points).toHaveLength(4);
  for (const point of points) expect(screen.getByText(point)).toBeTruthy();
  expect(screen.getByRole<HTMLTextAreaElement>('textbox').rows).toBeGreaterThanOrEqual(5);
});

test('the top-bar clock counts down the speaking preparation, and is the only timer on that screen', async () => {
  vi.useFakeTimers();
  const hosted = host();
  seedExam(hosted, ['reading', 'listening', 'writing']);
  hosted.speechListener.outcomes.push(heard('Buenas tardes.'));
  await mount(hosted, stageRoute);
  press(examCopy.startPaper('Speaking'));
  await flush();
  await flush();
  press(copy.continueLabel);
  const prepMs = paperFor(examForm, 'speaking').prepSeconds * 1000;
  expect(screen.getByRole('timer').getAttribute('aria-label')).toBe(clockLabel(prepMs));
  await tick(hosted, 240000);
  expect(screen.getByRole('timer').getAttribute('aria-label')).toBe(clockLabel(prepMs - 240000));
});

test('a level skill that is left and opened again starts its clock from the saved remainder', async () => {
  vi.useFakeTimers();
  const hosted = host();
  await mount(hosted, levelRoute);
  card('Reading');
  const limitMs = paperFor(levelForm, 'reading').timeLimitSeconds * 1000;
  expect(screen.getByRole('timer').getAttribute('aria-label')).toBe(clockLabel(limitMs));
  await tick(hosted, 300000);
  expect(screen.getByRole('timer').getAttribute('aria-label')).toBe(clockLabel(limitMs - 300000));
  press(copy.leaveTheTest);
  confirm(copy.leaveForNow);
  card('Reading');
  expect(screen.getByRole('timer').getAttribute('aria-label')).toBe(clockLabel(limitMs - 300000));
});

test('the exam entrance keeps the minutes left of the running paper live while it stays mounted', async () => {
  vi.useFakeTimers();
  const hosted = host();
  seedExam(hosted, [], 'reading');
  await mount(hosted, stageRoute);
  const limit = paperFor(examForm, 'reading').timeLimitSeconds;
  expect(screen.getByText(examCopy.minutesLeft(Math.ceil(limit / 60)))).toBeTruthy();
  await tick(hosted, 3 * 60000);
  expect(screen.getByText(examCopy.minutesLeft(Math.ceil((limit - 180) / 60)))).toBeTruthy();
  press(examCopy.continuePaper('Reading'));
  expect(screen.getByRole('timer').getAttribute('aria-label')).toBe(clockLabel(limit * 1000 - 180000));
});

test('the exam entrance refreshes the minutes left when the page returns to the foreground', async () => {
  const hosted = host();
  seedExam(hosted, [], 'reading');
  await mount(hosted, stageRoute);
  const limit = paperFor(examForm, 'reading').timeLimitSeconds;
  hosted.clock.advance(5 * 60000);
  await act(async () => { document.dispatchEvent(new Event('visibilitychange')); await Promise.resolve(); });
  expect(screen.getByText(examCopy.minutesLeft(Math.ceil((limit - 300) / 60)))).toBeTruthy();
});

test('Next and Back start the new question at the top of the dock and move focus to its prompt', async () => {
  const hosted = host();
  await mount(hosted, levelRoute);
  card('Reading');
  const dock = document.querySelector<HTMLElement>('.check-dock__scroll');
  if (dock === null) throw new Error('No dock.');
  dock.scrollTop = 120;
  press(copy.next);
  const prompt = document.querySelector<HTMLElement>('.check-question');
  expect(prompt).not.toBeNull();
  expect(document.activeElement).toBe(prompt);
  expect(document.querySelector<HTMLElement>('.check-dock__scroll')?.scrollTop).toBe(0);
  press(copy.backOne);
  expect(document.activeElement).toBe(document.querySelector('.check-question'));
});

test('pressing Start task 2 moves focus to the top-bar heading once, and clock ticks do not move it again', async () => {
  vi.useFakeTimers();
  const hosted = host();
  await mount(hosted, levelRoute);
  card('Reading');
  const first = paperFor(levelForm, 'reading').tasks[0];
  if (first === undefined) throw new Error('Missing task.');
  // Right answers keep the skill going (a wrong run ends it early).
  for (const item of first.items.filter((entry) => !entry.isExample)) {
    const right = item.options.find((option) => option.id === item.answerKey.correctOptionId);
    const label = right?.text ?? right?.label ?? '';
    fireEvent.click(screen.getAllByRole('button').find((button) => (button.getAttribute('aria-label') ?? '').endsWith(label)) as HTMLElement);
    press(screen.queryByRole('button', { name: copy.finishTask }) === null ? copy.next : copy.finishTask);
  }
  confirm(copy.finishTask);
  press(copy.startTask(2));
  const heading = screen.getByRole('heading', { level: 1 });
  expect(document.activeElement).toBe(heading);
  (screen.getAllByRole('button')[0] as HTMLElement).focus();
  await tick(hosted, 3000);
  expect(document.activeElement).not.toBe(heading);
});

test('the speaking preparation keeps the topic choices open after one is picked', async () => {
  vi.useFakeTimers();
  const hosted = host();
  seedExam(hosted, ['reading', 'listening', 'writing']);
  hosted.speechListener.outcomes.push(heard('Buenas tardes.'));
  await mount(hosted, stageRoute);
  press(examCopy.startPaper('Speaking'));
  await flush();
  await flush();
  press(copy.continueLabel);
  const cards = paperFor(examForm, 'speaking').tasks[0]?.passages ?? [];
  const [first, second] = [cards[0]?.title ?? copy.promptChoiceLabel(1), cards[1]?.title ?? copy.promptChoiceLabel(2)];
  const choices = paperFor(examForm, 'speaking').tasks.flatMap((task) => task.passages.length > 1 ? [task] : []);
  expect(choices.length).toBeGreaterThan(0);
  const topic = choices[0]?.passages ?? [];
  const names = topic.map((entry, i) => entry.title ?? copy.promptChoiceLabel(i + 1));
  const [one, two] = [names[0] ?? first, names[1] ?? second];
  fireEvent.click(screen.getByRole('button', { name: one }));
  expect(screen.getByRole('button', { name: one }).getAttribute('aria-pressed')).toBe('true');
  expect(screen.getByRole('button', { name: two }).getAttribute('aria-pressed')).toBe('false');
  fireEvent.click(screen.getByRole('button', { name: two }));
  expect(screen.getByRole('button', { name: two }).getAttribute('aria-pressed')).toBe('true');
  expect(screen.getByRole('button', { name: one }).getAttribute('aria-pressed')).toBe('false');
});

test('answer options are a labelled group of toggle buttons, never a radiogroup', async () => {
  const hosted = host();
  await mount(hosted, stageRoute);
  press(examCopy.startPaper('Reading'));
  press(copy.next);
  expect(screen.queryByRole('radiogroup')).toBeNull();
  const group = screen.getByRole('group', { name: copy.answerChoicesLabel });
  expect(within(group).getAllByRole('button').every((button) => button.hasAttribute('aria-pressed'))).toBe(true);
});

test('a paper that runs out with the leave sheet open moves focus to the new heading', async () => {
  vi.useFakeTimers();
  const hosted = host();
  await mount(hosted, stageRoute);
  press(examCopy.startPaper('Reading'));
  press(copy.leaveTheTest);
  expect(screen.getByRole('dialog')).toBeTruthy();
  hosted.clock.advance(paperFor(examForm, 'reading').timeLimitSeconds * 1000);
  await tick(hosted, 1000);
  const heading = screen.getByRole('heading', { name: examCopy.timeIsUp });
  expect(document.activeElement).toBe(heading);
});

test('each exam result screen takes focus on its heading', async () => {
  vi.useFakeTimers();
  const hosted = host();
  seedExam(hosted, ['reading', 'listening', 'writing']);
  hosted.speechListener.outcomes.push(heard('Buenas tardes.'));
  await mount(hosted, stageRoute);
  press(examCopy.startPaper('Speaking'));
  await flush();
  await flush();
  press(copy.continueLabel);
  hosted.clock.advance((paperFor(examForm, 'speaking').prepSeconds + paperFor(examForm, 'speaking').timeLimitSeconds) * 1000);
  await tick(hosted, 1000);
  expect(document.activeElement).toBe(screen.getByRole('heading', { name: examCopy.timeIsUp }));
  press(copy.seeYourResults);
  expect(document.activeElement?.tagName).toBe('H1');
});

test('the writing range bar and its labels mirror in right-to-left', () => {
  const css = readFileSync(`${process.cwd()}/src/check.css`, 'utf8');
  expect(css).toMatch(/\.check-range__bar:dir\(rtl\)\s*\{[^}]*to left/u);
  expect(css).toMatch(/\.check-range > span:dir\(rtl\)\s*\{[^}]*translateX\(50%\)/u);
});

test('an exam match task shows every shared option as a card, and compact letter keys with the footer in the dock', async () => {
  const hosted = host();
  const checkStore = new CheckStore(hosted.progress, hosted.keyValueStore, 'es');
  const now = hosted.clock.nowMs();
  const fresh = freshExam(examForm, now);
  checkStore.saveExamSession(withExamPaper(fresh, 'reading', { ...examPaper(fresh, 'reading'), startedAtMs: now, taskIndex: 1, pageIndex: 1 }));
  await mount(hosted, stageRoute);
  press(examCopy.continuePaper('Reading'));
  const task = paperFor(examForm, 'reading').tasks[1];
  if (task === undefined) throw new Error('Missing task.');
  expect(document.querySelectorAll('.check-match-card')).toHaveLength(task.sharedOptions.length);
  expect(document.querySelector('[role="tablist"]')).toBeNull();
  const keys = within(screen.getByRole('group', { name: copy.answerChoicesLabel })).getAllByRole('button');
  expect(keys).toHaveLength(task.sharedOptions.length);
  expect(keys.every((key) => key.hasAttribute('aria-pressed'))).toBe(true);
  // The footer is a sibling of the scrolling part of the dock, so a tall dock never pushes it away.
  const bar = document.querySelector('.check-dock__bar');
  expect(bar?.querySelector('button')?.textContent).toBe(copy.back);
  expect(bar?.parentElement?.querySelector('.check-dock__scroll')?.contains(bar)).toBe(false);
  fireEvent.click(keys[1] as HTMLElement);
  expect(keys[1]?.getAttribute('aria-pressed')).toBe('true');
  expect(document.querySelectorAll('.check-match-card[data-selected="true"]')).toHaveLength(1);
});

test('going back to the worked example moves focus to the example, not to the page', async () => {
  const hosted = host();
  const checkStore = new CheckStore(hosted.progress, hosted.keyValueStore, 'es');
  const now = hosted.clock.nowMs();
  const fresh = freshExam(examForm, now);
  checkStore.saveExamSession(withExamPaper(fresh, 'reading', { ...examPaper(fresh, 'reading'), startedAtMs: now, taskIndex: 0, pageIndex: 1 }));
  await mount(hosted, stageRoute);
  press(examCopy.continuePaper('Reading'));
  press(copy.back);
  expect(screen.getByText(examCopy.exampleLabel)).toBeTruthy();
  const target = document.querySelector('.check-question');
  expect(target).not.toBeNull();
  expect(document.activeElement).toBe(target);
});

test('a tap on a gap leaves the fill-gap passage where it is', async () => {
  const hosted = host();
  const checkStore = new CheckStore(hosted.progress, hosted.keyValueStore, 'es');
  const now = hosted.clock.nowMs();
  checkStore.saveInProgress({
    skill: 'reading', testId: levelForm.id, taskIndex: 3, itemIndex: 0, answers: {}, startedAtMs: now, updatedAtMs: now, elapsedSeconds: 0,
  });
  await mount(hosted, levelRoute);
  card('Reading');
  const area = document.querySelector<HTMLElement>('.check-scroll');
  if (area === null) throw new Error('No passage area.');
  area.scrollTop = 150;
  fireEvent.click(screen.getByRole('button', { name: copy.gapOf(3, 8) }));
  expect(screen.getByRole('button', { name: copy.gapOf(3, 8) }).getAttribute('aria-pressed')).toBe('true');
  expect(area.scrollTop).toBe(150);
});
