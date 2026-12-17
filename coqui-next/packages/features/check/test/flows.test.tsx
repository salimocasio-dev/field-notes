// @vitest-environment jsdom
import { ALLOW_ALL_ENTITLEMENTS, Mulberry32, SPANISH, type AppRoute, type Language, type SpeechResult, type TownSnapshot } from '@coqui/contracts';
import { PalabrasStore } from '@coqui/progress';
import { createFakeHost } from '@coqui/testing';
import type { ComponentType } from 'react';
import { CoquiProvider, type CoquiServices } from '@coqui/wiring';
import { act, cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, expect, test, vi } from 'vitest';
import { examPaper, freshExam, withExamPaper } from '../src/exam-session.ts';
import { createCheckModule, type CheckModuleOptions, type CheckRoute } from '../src/index.ts';
import { fields, paperFor, string } from '../src/models.ts';
import { CheckStore } from '../src/store.ts';
import { copy } from '../src/wording.ts';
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
  expect(screen.getByText(copy.unavailable)).toBeTruthy();
  press(copy.back);
  expect(other.navigator.back).toHaveBeenCalledTimes(1);
  view.unmount();
  await mount(host(), stageRoute, { stageExam: null });
  expect(screen.getByText(copy.unavailable)).toBeTruthy();
});

test('does not start a timed sitting when even one required recording is missing', async () => {
  const hosted = host();
  const missing = loadedExam.requiredClipIds.at(-1);
  if (missing === undefined) throw new Error('Missing exam clip references.');
  await mount(hosted, stageRoute, { stageExam: { ...loadedExam, missingRecordedClipIds: [missing] } });
  expect(screen.getByText(copy.unavailable)).toBeTruthy();
  expect(screen.queryByRole('button', { name: 'Start reading' })).toBeNull();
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
  press('Continue reading');
  expect(screen.getByText(copy.question(1, 5))).toBeTruthy();
});

test('resumes the real reading question and the seed, then scores an incomplete task against all 38 points', async () => {
  const hosted = host();
  const view = await mount(hosted, levelRoute);
  press('Start reading');
  const task = paperFor(levelForm, 'reading').tasks[0];
  const first = task?.items[0];
  const choice = first?.options.find(({ id }) => id === first.answerKey.correctOptionId);
  if (first === undefined || choice?.text === undefined) throw new Error('Missing reading options.');
  expect(screen.getByText(first.prompt)).toBeTruthy();
  fireEvent.click(screen.getByText(choice.text));
  press(copy.next);
  press(copy.back);
  confirm(copy.leave);
  const saved = hosted.progress.skillCheckInProgress('reading');
  expect(saved?.itemIndex).toBe(1);
  expect(saved?.answers[first.id]).toBe(choice.id);
  expect(typeof saved?.answers['_check_seed']).toBe('number');
  view.unmount();
  await mount(hosted, levelRoute);
  press('Continue reading');
  expect(screen.getByText(copy.question(2, 5))).toBeTruthy();
  press(copy.finishTask);
  confirm(copy.finishTask);
  expect(screen.getByText(copy.stoppedEarly)).toBeTruthy();
  expect(hosted.progress.skillCheckResult('reading')?.points).toBe(7);
  expect(hosted.progress.skillCheckInProgress('reading')).toBeNull();
});

test('keeps independent writing drafts and stores chosen material and accents', async () => {
  const hosted = host();
  await mount(hosted, levelRoute);
  press('Start writing');
  const first = paperFor(levelForm, 'writing').tasks[0]?.items[0];
  if (first === undefined) throw new Error('Missing writing item.');
  fireEvent.change(screen.getByRole('textbox', { name: first.prompt }), { target: { value: 'Hola' } });
  const editor = screen.getByRole<HTMLTextAreaElement>('textbox', { name: first.prompt });
  editor.setSelectionRange(4, 4);
  press(copy.type('ñ'));
  expect(editor.value).toBe('Holañ');
  press(copy.nextTask);
  press(copy.option(2));
  const second = paperFor(levelForm, 'writing').tasks[1];
  const item = second?.items[0];
  if (item === undefined) throw new Error('Missing writing item.');
  fireEvent.change(screen.getByRole('textbox', { name: item.prompt }), { target: { value: 'Elijo este tema.' } });
  press(copy.taskLabel(1));
  expect(screen.getByRole<HTMLTextAreaElement>('textbox', { name: first.prompt }).value).toBe('Holañ');
  const saved = hosted.progress.skillCheckInProgress('writing');
  expect(saved?.answers[item.id]).toBe('Elijo este tema.');
  expect(fields(saved?.answers['_check_writing_choices'])[second?.id ?? '']).toBe(second?.passages[1]?.id);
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
  press('Start listening');
  await flush();
  const tones = () => hosted.clipPlayer.calls.filter((call) => call.kind === 'tone');
  expect(tones()).toEqual([{ kind: 'tone', hz: 440, options: { dur: 0.25 } }]);
  await tick(hosted, 1500);
  expect(tones()).toHaveLength(2);
  press(copy.soundStart);
  await tick(hosted, 1500);
  expect(tones()).toHaveLength(2);
  expect(hosted.progress.skillCheckInProgress('listening')).not.toBeNull();
});

test('a pending sound sample cannot block the microphone check or count as speech', async () => {
  const hosted = host();
  hosted.clipPlayer.outcomes.push('pending');
  await mount(hosted, levelRoute);
  press('Start speaking');
  await flush();
  press(copy.soundContinue);
  expect(hosted.clipPlayer.calls.some(({ kind }) => kind === 'stop')).toBe(true);
  expect(screen.getByRole<HTMLButtonElement>('button', { name: copy.startSpeaking }).disabled).toBe(true);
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
  press('Start listening');
  await flush();
  expect(hosted.clipPlayer.calls).toContainEqual({ kind: 'tone', hz: 440, options: { dur: 0.25 } });
  press(copy.soundStart);
  await flush();
  expect(screen.getByText(copy.example)).toBeTruthy();
});

test('unlocks listening from a click, retries failure, saves two plays and ignores an unmounted turn', async () => {
  vi.useFakeTimers();
  const hosted = host();
  const view = await mount(hosted, levelRoute);
  press('Start listening');
  expect(hosted.clipPlayer.calls[0]?.kind).toBe('unlock');
  await flush();
  press(copy.soundStart);
  await flush();
  const task = paperFor(levelForm, 'listening').tasks[0];
  if (task?.clipId === undefined) throw new Error('Missing listening recording.');
  hosted.clipPlayer.outcomes.push(false);
  await tick(hosted, 2000);
  expect(screen.getByText(copy.audioFailed)).toBeTruthy();
  expect(fields(hosted.progress.skillCheckInProgress('listening')?.answers['_check_audio_plays'])[task.id]).toBeUndefined();
  press(copy.audioRetry);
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
  press('Continue listening');
  await flush();
  await tick(hosted, 3000);
  expect(fields(hosted.progress.skillCheckInProgress('listening')?.answers['_check_audio_plays'])[task.id]).toBe(2);
  expect(screen.getByText('End of recording')).toBeTruthy();
});

test('requires actual mic input, cancels on timeout, and ignores a recognizer callback from the previous step', async () => {
  vi.useFakeTimers();
  const hosted = host();
  await mount(hosted, levelRoute);
  press('Start speaking');
  await flush();
  press(copy.soundContinue);
  expect(screen.getByRole<HTMLButtonElement>('button', { name: copy.startSpeaking }).disabled).toBe(true);
  press(copy.testMic);
  await flush();
  expect(screen.getByText(copy.noSpeech)).toBeTruthy();
  hosted.speechListener.outcomes.push(heard('Buenas tardes.'));
  press(copy.retryMic);
  await flush();
  press(copy.startSpeaking);
  await flush();
  hosted.speechListener.outcomes.push('pending');
  press(copy.speakNow);
  await flush();
  const active = hosted.speechListener.calls.at(-1);
  if (active === undefined) throw new Error('The recognizer did not start.');
  hosted.clock.advance(paperFor(levelForm, 'speaking').timeLimitSeconds * 1000);
  await tick(hosted, 1000);
  active.finish(heard('Una respuesta que llegó después del tiempo.'));
  await flush();
  expect(screen.getByText(copy.timedOut)).toBeTruthy();
  expect(hosted.progress.skillCheckResult('speaking')?.points).toBe(0);
  expect((await active.result).error).toBe('aborted');
});

test('runs a DELE sitting in paper order, shows the picture example, and persists failed cooldown', async () => {
  vi.useFakeTimers();
  const hosted = host();
  await mount(hosted, stageRoute);
  press('Start reading');
  expect(screen.getByText(copy.example)).toBeTruthy();
  hosted.clock.advance(paperFor(examForm, 'reading').timeLimitSeconds * 1000);
  await tick(hosted, 1000);
  press('Start listening');
  await flush();
  press(copy.soundStart);
  await flush();
  expect(screen.getByRole('img')).toBeTruthy();
  hosted.clock.advance(paperFor(examForm, 'listening').timeLimitSeconds * 1000);
  await tick(hosted, 1000);
  press('Start writing');
  press(copy.finishPaper);
  confirm(copy.finishPaper);
  press('Start speaking');
  await flush();
  press(copy.soundContinue);
  hosted.speechListener.outcomes.push(heard('Buenas tardes.'));
  press(copy.testMic);
  await flush();
  press(copy.startSpeaking);
  expect(screen.getByRole('heading', { name: copy.prep })).toBeTruthy();
  hosted.clock.advance((paperFor(examForm, 'speaking').prepSeconds + paperFor(examForm, 'speaking').timeLimitSeconds) * 1000);
  await tick(hosted, 1000);
  press(copy.seeResults);
  expect(screen.getByRole('heading', { name: copy.fail })).toBeTruthy();
  expect(screen.getByText(copy.retakeAfter(7))).toBeTruthy();
  expect(hosted.progress.stageExamResults).toHaveLength(1);
  expect(hosted.progress.a1Done).toBe(false);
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
  press('Continue speaking');
  await flush();
  expect(screen.getByText(followUp.prompt)).toBeTruthy();
  expect(screen.getByText(transcript)).toBeTruthy();
  press(copy.doneSpeaking);
  press(copy.seeResults);
  expect(screen.getByRole('heading', { name: copy.pass })).toBeTruthy();
  expect(hosted.progress.a1Done).toBe(true);
  expect(hosted.progress.cefrLevel).toBe('A2');
  expect(hosted.progress.stageExamResults).toHaveLength(1);
  press(copy.startLearning);
  expect(hosted.navigator.go).toHaveBeenCalledWith({ type: 'tabRoute', tab: 'map' });
});
