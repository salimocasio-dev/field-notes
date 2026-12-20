import {
  addAddedWord,
  makeAddedWord,
  type AppRoute,
  type ClipInfo,
  type DictionaryMeaning,
  type HeardLine,
} from '@coqui/contracts';
import { FakeClock } from '@coqui/testing';
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { StrictMode } from 'react';
import { describe, expect, it, vi } from 'vitest';
import {
  AddBoxSheetBody,
  RepasoData,
  TappableSentenceLine,
  WORDS_WORDING,
  WordPictureIndex,
  WordSheet,
  WordsScreen,
  WordsTab,
  wordsModule,
} from '../src/index.ts';
import {
  addedRig,
  ARABIC,
  FakeWordDictionary,
  GateClips,
  makeClip,
  makePair,
  makePlace,
  makeRepasoSentence,
  makeRepasoWord,
  makeWordPicture,
  RawGetterCourseCatalog,
  Rig,
  TestCourseCatalog,
  withProvider,
} from './support.tsx';

function renderWordsTab<TCourse extends TestCourseCatalog | RawGetterCourseCatalog>(
  rig: Rig<TCourse>,
) {
  return render(
    withProvider(
      rig,
      <WordsTab
        course={rig.course}
        progress={rig.progress}
        clock={rig.clock}
        clips={rig.clips}
        haptics={rig.haptics}
        nav={rig.nav}
        phoneVoice={rig.phoneVoice}
        wordDictionary={rig.dictionary}
      />,
    ),
  );
}

describe('WordsTab & WordsScreen', () => {
  it('shows Listening and Speaking on A1, hides Reading, and opens Reading on A2+', async () => {
    const rig = addedRig();
    rig.seedWord('casa', { ear: 2, mouth: 1, mouthN: 1, read: 3, due: 1, mouthDue: 2, readDue: 4 });
    const { unmount } = renderWordsTab(rig);

    await screen.findByTestId('word-row:casa');
    expect(screen.getByRole('tab', { name: WORDS_WORDING.listening })).toBeInTheDocument();
    expect(screen.getByRole('tab', { name: WORDS_WORDING.speaking })).toBeInTheDocument();
    expect(screen.queryByRole('tab', { name: WORDS_WORDING.reading })).toBeNull();
    unmount();

    rig.setCefr('A2');
    renderWordsTab(rig);
    const readingTab = await screen.findByRole('tab', { name: WORDS_WORDING.reading });
    expect(readingTab).toBeInTheDocument();

    const earRow = screen.getByTestId('word-row:casa');
    expect(within(earRow).getByRole('img', { name: 'Stage 2 of 4' })).toBeInTheDocument();

    fireEvent.click(screen.getByRole('tab', { name: WORDS_WORDING.speaking }));
    const mouthRow = screen.getByTestId('word-row:casa');
    expect(within(mouthRow).getByRole('img', { name: 'Stage 1 of 4' })).toBeInTheDocument();

    fireEvent.click(readingTab);
    const readRow = screen.getByTestId('word-row:casa');
    expect(within(readRow).getByRole('img', { name: 'Stage 3 of 4' })).toBeInTheDocument();
  });

  it('shows skill-specific empty states', async () => {
    const rig = new Rig();
    rig.setCefr('A2');
    renderWordsTab(rig);

    expect(await screen.findByText(WORDS_WORDING.emptyListening)).toBeInTheDocument();
    fireEvent.click(screen.getByRole('tab', { name: WORDS_WORDING.speaking }));
    expect(screen.getByText(WORDS_WORDING.emptySpeaking)).toBeInTheDocument();
    fireEvent.click(screen.getByRole('tab', { name: WORDS_WORDING.reading }));
    expect(screen.getByText(WORDS_WORDING.emptyReading)).toBeInTheDocument();
    expect(screen.getByTestId('words-review-done')).toHaveTextContent(
      WORDS_WORDING.nothingToReview,
    );
  });

  it('navigates to reviewRoute when clicking due card or Start review, and shows Practice now or parked later today when none due', async () => {
    const rig = addedRig();
    rig.seedWord('casa', { ear: 1, due: -1 });
    const { unmount } = renderWordsTab(rig);

    await screen.findByTestId('words-due-count');
    expect(screen.getByTestId('words-due-count')).toHaveTextContent('1');
    fireEvent.click(screen.getByTestId('words-due-card'));
    expect(rig.nav.routes).toEqual([{ type: 'reviewRoute', practice: false }]);

    fireEvent.click(within(screen.getByTestId('words-review-button')).getByRole('button'));
    expect(rig.nav.routes).toHaveLength(2);
    unmount();

    const rig2 = new Rig({
      course: rig.course,
      palabrasJsScheduler: true,
    });
    const laterToday = rig2.now + 2 * 60 * 60 * 1000;
    rig2.seedWord('casa', { ear: 2, dueMs: laterToday, earAparc: laterToday });
    renderWordsTab(rig2);

    await screen.findByTestId('words-review-done');
    expect(screen.getByTestId('words-due-count')).toHaveTextContent('0');
    expect(screen.getByTestId('words-review-done')).toHaveTextContent(
      WORDS_WORDING.backLaterToday(1),
    );
    fireEvent.click(within(screen.getByTestId('words-practice-button')).getByRole('button'));
    expect(rig2.nav.routes).toEqual([{ type: 'reviewRoute', practice: true }]);
  });

  it('adds course, unknown (with dictionary prefill & manual edit preservation), and shows notice & already state', async () => {
    const dict = new FakeWordDictionary({
      languageCode: 'es',
      entries: {
        gato: [{ headword: 'gato', meaning: 'cat' }],
        perro: [{ headword: 'perro', meaning: 'dog' }],
      },
    });
    const rig = addedRig({ zapatoInCourse: true, dictionary: dict });
    rig.phoneVoice.supportedLocales.add('es-US');
    renderWordsTab(rig);

    await screen.findByTestId('words-add-pill');
    fireEvent.click(within(screen.getByTestId('words-add-pill')).getByRole('button'));

    const wordInput = await screen.findByTestId('add-word-field');
    // Course word suggestion -> Use typed -> Unknown word with dict prefill.
    fireEvent.change(wordInput, { target: { value: 'pajaro' } });
    expect(screen.getByText('pájaro')).toBeInTheDocument();
    fireEvent.click(screen.getByTestId('add-use-typed'));
    expect(screen.getByText(WORDS_WORDING.tagNotInCourse)).toBeInTheDocument();

    fireEvent.change(wordInput, { target: { value: 'gato' } });
    const meaningInput = await screen.findByTestId('add-meaning-field');
    await waitFor(() => {
      expect(meaningInput).toHaveValue('cat');
    });

    // PhoneVoice speaker appears for unknown word.
    expect(screen.getByTestId('phone-voice-speaker:gato')).toBeInTheDocument();

    // Switching initial letter clears meaning; manual edit stays on typo fix.
    fireEvent.change(meaningInput, { target: { value: 'kitty' } });
    fireEvent.change(wordInput, { target: { value: 'gatos' } });
    expect(screen.getByTestId('add-meaning-field')).toHaveValue('kitty');

    fireEvent.change(wordInput, { target: { value: 'perro' } });
    await waitFor(() => {
      expect(screen.getByTestId('add-meaning-field')).toHaveValue('dog');
    });

    fireEvent.click(within(screen.getByTestId('add-submit')).getByRole('button'));

    await waitFor(() => {
      expect(screen.getByTestId('words-notice')).toHaveTextContent('perro');
    });
    expect(rig.progress.addedWord('perro')?.meaning).toBe('dog');

    // Re-open add sheet and verify "Already in your words".
    fireEvent.click(within(screen.getByTestId('words-add-pill')).getByRole('button'));
    fireEvent.change(await screen.findByTestId('add-word-field'), { target: { value: 'perro' } });
    expect(screen.getByText(WORDS_WORDING.tagAlready)).toBeInTheDocument();
    expect(screen.getByTestId('add-already-back')).toHaveTextContent(WORDS_WORDING.comesBackToday);
  });

  it('opens WordSheet with dictionary Means fallback, tappable sentence words without dead taps, and 2-step Remove', async () => {
    const dict = new FakeWordDictionary({
      languageCode: 'es',
      entries: {
        casa: [{ headword: 'casa', meaning: 'house' }],
        grande: [{ headword: 'grande', meaning: 'big' }],
      },
    });
    const clips = new Map<string, ClipInfo>([
      ['c-heard', makeClip('c-heard', 'La casa grande.')],
    ]);
    const heardLines = new Map<string, readonly HeardLine[]>([
      [
        'mesa',
        [
          {
            storyId: 's1',
            storyTitle: 'La Casa',
            clipId: 'c-heard',
            text: 'La casa grande.',
          },
        ],
      ],
    ]);
    const course = new TestCourseCatalog({
      places: [makePlace('casa', 1, 'La casa', ['s1'])],
      pairs: [makePair('casa')],
      clips,
      heardLines,
      repaso: new RepasoData(
        [
          makeRepasoSentence({
            clip: 'c-heard',
            story: 's1',
            text: 'La casa grande.',
            tokens: ['la', 'casa', 'grande'],
            forbidden: ['casa'],
          }),
        ],
        [
          makeRepasoWord({
            word: 'casa',
            meaning: 'house',
            solo: null,
            pairLines: [{ clip: 'p-casa', text: 'La casa.', story: null }],
          }),
        ],
      ),
      wordPictureIndex: new WordPictureIndex([
        makeWordPicture({ word: 'casa', image: 'word_assets/casa.png' }),
      ]),
    });

    const rig = new Rig({ course, dictionary: dict });
    rig.played('s1');
    rig.phoneVoice.supportedLocales.add('es-US');
    addAddedWord(
      rig.progress,
      makeAddedWord({
        word: 'mesa',
        meaning: 'table',
        sentence: 'La mesa grande.',
        addedAt: rig.now,
      }),
    );

    renderWordsTab(rig);

    const mesaRow = await screen.findByTestId('word-row:mesa');
    fireEvent.click(mesaRow);

    const sheet = await screen.findByTestId('word-sheet-body');
    expect(within(sheet).getByText(WORDS_WORDING.youAddedThis)).toBeInTheDocument();
    expect(within(sheet).getByTestId('phone-voice-speaker:mesa')).toBeInTheDocument();

    // Wait for dictionary lookups on sentence tokens.
    await waitFor(() => {
      const buttons = within(sheet).getAllByRole('button', { name: 'grande' });
      expect(buttons.length).toBeGreaterThan(0);
    });
    // Word "La" is not in dictionary -> plain text, never a dead tap button!
    expect(within(sheet).queryByRole('button', { name: 'La' })).toBeNull();

    // Tap "grande" -> opens meaning popover + updates live region; Escape closes it.
    const grandeBtns = within(sheet).getAllByRole('button', { name: 'grande' });
    const firstGrandeBtn = grandeBtns[0];
    expect(firstGrandeBtn).toBeDefined();
    if (firstGrandeBtn !== undefined) fireEvent.click(firstGrandeBtn);
    expect(within(sheet).getByTestId('word-tap-popover')).toHaveTextContent('big');
    const statuses = within(sheet).getAllByRole('status');
    expect(statuses.some((el) => el.textContent.includes('grande, big'))).toBe(true);

    fireEvent.keyDown(document, { key: 'Escape' });
    expect(within(sheet).queryByTestId('word-tap-popover')).toBeNull();

    // Tap again and close on outside pointerdown; edit non-course meaning and commit on blur/Enter.
    if (firstGrandeBtn !== undefined) fireEvent.click(firstGrandeBtn);
    expect(within(sheet).getByTestId('word-tap-popover')).toBeInTheDocument();
    fireEvent.pointerDown(document.body);
    expect(within(sheet).queryByTestId('word-tap-popover')).toBeNull();

    const meaningField = within(sheet).getByTestId('word-sheet-meaning-field');
    fireEvent.change(meaningField, { target: { value: '   ' } });
    fireEvent.blur(meaningField);
    expect(meaningField).toHaveValue('table');
    fireEvent.change(meaningField, { target: { value: 'dining table' } });
    fireEvent.keyDown(meaningField, { key: 'Enter' });
    expect(rig.progress.addedWord('mesa')?.meaning).toBe('dining table');

    // 2-step Remove from Repaso: Keep it returns, Remove removes and closes sheet.
    fireEvent.click(within(sheet).getByTestId('word-sheet-remove'));
    fireEvent.click(within(within(sheet).getByTestId('word-sheet-keep')).getByRole('button'));
    expect(within(sheet).getByTestId('word-sheet-remove')).toBeInTheDocument();

    fireEvent.click(within(sheet).getByTestId('word-sheet-remove'));
    fireEvent.click(
      within(within(sheet).getByTestId('word-sheet-remove-confirm')).getByRole('button'),
    );

    await waitFor(() => {
      expect(screen.queryByTestId('word-sheet-body')).toBeNull();
    });
    expect(rig.progress.addedWord('mesa')).toBeNull();
  });

  it('shows dictionary Means fallback on WordSheet for course word without course meaning', async () => {
    const dict = new FakeWordDictionary({
      languageCode: 'es',
      entries: {
        luna: [{ headword: 'luna', meaning: 'moon' }],
      },
    });
    const course = new TestCourseCatalog({
      pairs: [makePair('luna')],
    });
    const rig = new Rig({ course, dictionary: dict });
    rig.seedWord('luna', { ear: 1, due: 2 });
    renderWordsTab(rig);

    fireEvent.click(await screen.findByTestId('word-row:luna'));
    const sheet = await screen.findByTestId('word-sheet-body');
    await waitFor(() => {
      expect(within(sheet).getByText('moon')).toBeInTheDocument();
    });
  });

  it('routes addWordRoute via WordsScreen and swaps inline to WordSheet on See', async () => {
    const rig = addedRig();
    const route: AppRoute = { type: 'addWordRoute' };
    expect(wordsModule.owns(route)).toBe(true);
    expect(wordsModule.owns({ type: 'tabRoute', tab: 'words' })).toBe(true);
    expect(wordsModule.owns({ type: 'tabRoute', tab: 'map' })).toBe(false);

    render(withProvider(rig, <WordsScreen route={route} />));
    const input = await screen.findByTestId('add-word-field');
    fireEvent.change(input, { target: { value: 'casa' } });

    const seeBtn = within(screen.getByTestId('add-see')).getByRole('button');
    fireEvent.click(seeBtn);

    const sheet = await screen.findByTestId('word-sheet-body');
    expect(within(sheet).getByText('house')).toBeInTheDocument();

    fireEvent.click(screen.getByRole('button', { name: 'Close' }));
    expect(rig.nav.backs).toBe(1);
  });

  it('supports Arabic RTL layout, dir/lang/data-script/translate=no, and RTL segmented arrow navigation', async () => {
    const course = new TestCourseCatalog({
      language: ARABIC,
      pairs: [makePair('بيت')],
    });
    const rig = new Rig({ course });
    rig.setCefr('A2');
    rig.seedWord('بيت', { ear: 2, due: 1 });
    renderWordsTab(rig);

    const tabRoot = await screen.findByTestId('words-tab');
    expect(tabRoot).toHaveAttribute('dir', 'rtl');
    const title = screen.getByRole('heading', { level: 1 });
    expect(title).toHaveAttribute('dir', 'rtl');
    expect(title).toHaveAttribute('lang', 'ar');
    expect(title).toHaveAttribute('data-script', 'Arab');
    expect(title).toHaveAttribute('translate', 'no');

    // In RTL, ArrowLeft advances forward from Listening -> Speaking.
    const listeningTab = screen.getByRole('tab', { name: WORDS_WORDING.listening });
    fireEvent.keyDown(listeningTab, { key: 'ArrowLeft' });
    expect(screen.getByRole('tab', { name: WORDS_WORDING.speaking })).toHaveAttribute(
      'aria-selected',
      'true',
    );
  });

  it('refreshes across local midnight and on visibilitychange when date advances', async () => {
    vi.useFakeTimers();
    try {
      const start = new Date(2026, 10, 19, 23, 59, 50, 0).getTime();
      const clock = new FakeClock(start);
      const course = new TestCourseCatalog({
        pairs: [makePair('casa')],
      });
      const rig = new Rig({ course, clock });
      const tomorrowMorning = new Date(2026, 10, 20, 4, 0, 0, 0).getTime();
      rig.seedWord('casa', { ear: 1, dueMs: tomorrowMorning });

      renderWordsTab(rig);
      await vi.waitFor(() => {
        expect(screen.getByTestId('words-due-count')).toHaveTextContent('0');
      });

      // Advance clock past midnight and fire midnight timer.
      clock.set(new Date(2026, 10, 20, 4, 1, 0, 0).getTime());
      await vi.advanceTimersByTimeAsync(15_000);
      await vi.waitFor(() => {
        expect(screen.getByTestId('words-due-count')).toHaveTextContent('1');
      });

      // Advance another day and trigger visibilitychange.
      rig.seedWord('casa', { ear: 2, dueMs: new Date(2026, 10, 21, 4, 0, 0, 0).getTime() });
      await vi.waitFor(() => {
        expect(screen.getByTestId('words-due-count')).toHaveTextContent('0');
      });
      clock.set(new Date(2026, 10, 21, 8, 0, 0, 0).getTime());
      Object.defineProperty(document, 'visibilityState', {
        configurable: true,
        value: 'visible',
      });
      document.dispatchEvent(new Event('visibilitychange'));
      await vi.waitFor(() => {
        expect(screen.getByTestId('words-due-count')).toHaveTextContent('1');
      });
    } finally {
      vi.useRealTimers();
    }
  });

  it('works end-to-end with ContentCatalog-style prototype getters returning raw JSON', async () => {
    const rawRepaso: Readonly<Record<string, unknown>> = {
      v: 1,
      frases: [],
      palabras: [
        {
          w: 'zapato',
          lugar: 'casa',
          puntua: 'cual',
          en: 'shoe',
          solo: 'solo-zapato',
          cual: [{ clip: 'p-zapato', text: 'Un zapato.' }],
        },
      ],
    };
    const rawPictures: Readonly<Record<string, unknown>> = {
      v: 1,
      palabras: [
        {
          w: 'zapato',
          lugar: 'casa',
          picturable: true,
          img: 'word_assets/zapato.png',
        },
      ],
    };

    const catalog = new RawGetterCourseCatalog({
      inner: new TestCourseCatalog({
        places: [makePlace('casa', 1, 'La casa', ['s1'])],
        pairs: [makePair('zapato')],
        clips: new Map([['solo-zapato', makeClip('solo-zapato', 'zapato')]]),
      }),
      rawRepaso,
      rawWordPictureIndex: rawPictures,
    });
    const rig = new Rig({ course: catalog });
    rig.seedWord('zapato', { ear: 1, due: -1 });

    renderWordsTab(rig);
    await screen.findByTestId('word-row:zapato');
    expect(screen.getByTestId('words-due-count')).toHaveTextContent('1');

    fireEvent.click(screen.getByTestId('word-row:zapato'));
    const sheet = await screen.findByTestId('word-sheet-body');
    expect(within(sheet).getByText('shoe')).toBeInTheDocument();
    expect(within(sheet).getByRole('img', { name: 'zapato' })).toHaveAttribute(
      'src',
      'libros/word_assets/zapato.png?v=39',
    );
  });

  it('preserves pending offline dictionary lookup across rerenders and progress.changes, while keeping manual edits', async () => {
    let resolveGato: ((value: readonly DictionaryMeaning[]) => void) | undefined;
    let resolvePerro: ((value: readonly DictionaryMeaning[]) => void) | undefined;
    const dict = new FakeWordDictionary({
      languageCode: 'es',
      onLookup: (word) =>
        new Promise<readonly DictionaryMeaning[]>((resolve) => {
          if (word === 'gato') resolveGato = resolve;
          else if (word === 'perro') resolvePerro = resolve;
          else resolve([]);
        }),
    });

    const rig = addedRig({ dictionary: dict });
    const makeEl = () =>
      withProvider(
        rig,
        <AddBoxSheetBody
          course={rig.course}
          progress={rig.progress}
          clock={rig.clock}
          clips={rig.clips}
          haptics={rig.haptics}
          phoneVoice={rig.phoneVoice}
          wordDictionary={rig.dictionary}
          close={() => undefined}
          onAdded={() => undefined}
          onSee={() => undefined}
        />,
      );

    const { rerender } = render(makeEl());
    const wordInput = await screen.findByTestId('add-word-field');
    fireEvent.change(wordInput, { target: { value: 'gato' } });

    // Trigger both an unrelated parent rerender and a progress.changes emission while pending.
    rerender(makeEl());
    rig.progress.add('goal');

    expect(resolveGato).toBeDefined();
    resolveGato?.([{ headword: 'gato', meaning: 'cat' }]);
    await waitFor(() => {
      expect(screen.getByTestId('add-meaning-field')).toHaveValue('cat');
    });

    // If learner edits meaning while lookup is still in flight, manual edit wins.
    fireEvent.change(wordInput, { target: { value: 'perro' } });
    fireEvent.change(screen.getByTestId('add-meaning-field'), { target: { value: 'puppy' } });
    resolvePerro?.([{ headword: 'perro', meaning: 'dog' }]);
    await waitFor(() => {
      expect(screen.getByTestId('add-meaning-field')).toHaveValue('puppy');
    });
  });

  it('plays and stops audio cleanly inside React StrictMode for AddBoxSheetBody and WordSheet', async () => {
    const clips = new GateClips();
    const course = new TestCourseCatalog({
      places: [makePlace('casa', 1, 'La casa', ['s1'])],
      pairs: [makePair('zapato')],
      clips: new Map([
        ['solo-zapato', makeClip('solo-zapato', 'zapato')],
        ['c-heard', makeClip('c-heard', 'Un zapato.')],
      ]),
      heardLines: new Map([
        [
          'zapato',
          [
            {
              storyId: 's1',
              storyTitle: 'La Casa',
              clipId: 'c-heard',
              text: 'Un zapato.',
            },
          ],
        ],
      ]),
      repaso: new RepasoData(
        [],
        [
          makeRepasoWord({
            word: 'zapato',
            meaning: 'shoe',
            solo: 'solo-zapato',
            pairLines: [{ clip: 'p-zapato', text: 'Un zapato.', story: null }],
          }),
        ],
      ),
    });
    const rig = new Rig({ course, clips });
    rig.seedWord('zapato', { ear: 1, due: 1 });
    const zapatoRecord = rig.progress.word('zapato');
    expect(zapatoRecord).not.toBeNull();

    const { unmount } = render(
      <StrictMode>
        {withProvider(
          rig,
          <AddBoxSheetBody
            course={rig.course}
            progress={rig.progress}
            clock={rig.clock}
            clips={rig.clips}
            haptics={rig.haptics}
            phoneVoice={rig.phoneVoice}
            wordDictionary={rig.dictionary}
            close={() => undefined}
            onAdded={() => undefined}
            onSee={() => undefined}
          />,
        )}
      </StrictMode>,
    );

    fireEvent.change(await screen.findByTestId('add-word-field'), { target: { value: 'zapato' } });
    const addSpeaker = await screen.findByTestId('speaker:solo-zapato');
    fireEvent.click(addSpeaker);
    await waitFor(() => {
      expect(addSpeaker).toHaveAttribute('aria-label', WORDS_WORDING.stopWord);
    });
    fireEvent.click(addSpeaker);
    expect(addSpeaker).toHaveAttribute('aria-label', WORDS_WORDING.hearWord);
    unmount();

    if (zapatoRecord !== null) {
      render(
        <StrictMode>
          {withProvider(
            rig,
            <WordSheet
              open
              onClose={() => undefined}
              record={zapatoRecord}
              picturePath={null}
              lines={[
                {
                  storyId: 's1',
                  storyTitle: 'La Casa',
                  clipId: 'c-heard',
                  text: 'Un zapato.',
                },
              ]}
              course={rig.course}
              progress={rig.progress}
              clock={rig.clock}
              clips={rig.clips}
              haptics={rig.haptics}
              phoneVoice={rig.phoneVoice}
              wordDictionary={rig.dictionary}
            />,
          )}
        </StrictMode>,
      );
      const lineBtn = await screen.findByTestId('heard-line-play:c-heard');
      fireEvent.click(lineBtn);
      await waitFor(() => {
        expect(clips.playedIds).toContain('c-heard');
      });
      clips.finish(true);
    }
  });

  it('does not leak phrase meaning onto individual tokens of a multi-word target', async () => {
    const dict = new FakeWordDictionary({
      languageCode: 'es',
      entries: {
        agua: [{ headword: 'agua', meaning: 'water' }],
      },
    });
    const rig = addedRig({ dictionary: dict });
    addAddedWord(
      rig.progress,
      makeAddedWord({
        word: 'por favor',
        meaning: 'please',
        sentence: 'Agua, por favor.',
        addedAt: rig.now,
      }),
    );

    renderWordsTab(rig);
    fireEvent.click(await screen.findByTestId('word-row:por favor'));
    const sheet = await screen.findByTestId('word-sheet-body');

    await waitFor(() => {
      expect(within(sheet).getByRole('button', { name: 'Agua' })).toBeInTheDocument();
    });
    // Neither "por" nor "favor" has a single-word dictionary entry, and "please" must not leak.
    expect(within(sheet).queryByRole('button', { name: 'por' })).toBeNull();
    expect(within(sheet).queryByRole('button', { name: 'favor' })).toBeNull();
  });

  it('suppresses needMeaning while dictionary lookup is pending, showing it only after settling empty or manual clear', async () => {
    let resolveGato: ((value: readonly DictionaryMeaning[]) => void) | undefined;
    let resolveNada: ((value: readonly DictionaryMeaning[]) => void) | undefined;
    const dict = new FakeWordDictionary({
      languageCode: 'es',
      onLookup: (word) =>
        new Promise<readonly DictionaryMeaning[]>((resolve) => {
          if (word === 'gato') resolveGato = resolve;
          else if (word === 'nada') resolveNada = resolve;
          else resolve([]);
        }),
    });

    const rig = addedRig({ dictionary: dict });
    render(
      withProvider(
        rig,
        <AddBoxSheetBody
          course={rig.course}
          progress={rig.progress}
          clock={rig.clock}
          clips={rig.clips}
          haptics={rig.haptics}
          phoneVoice={rig.phoneVoice}
          wordDictionary={rig.dictionary}
          close={() => undefined}
          onAdded={() => undefined}
          onSee={() => undefined}
        />,
      ),
    );

    const wordInput = await screen.findByTestId('add-word-field');
    fireEvent.change(wordInput, { target: { value: 'gato' } });
    // Lookup pending -> no premature validation error.
    expect(screen.queryByText(WORDS_WORDING.needMeaning)).toBeNull();

    resolveGato?.([{ headword: 'gato', meaning: 'cat; feline' }]);
    await waitFor(() => {
      // Autofill uses concise primary sense only.
      expect(screen.getByTestId('add-meaning-field')).toHaveValue('cat');
    });
    expect(screen.queryByText(WORDS_WORDING.needMeaning)).toBeNull();

    // Clearing meaning manually shows needMeaning immediately.
    fireEvent.change(screen.getByTestId('add-meaning-field'), { target: { value: '' } });
    expect(screen.getByText(WORDS_WORDING.needMeaning)).toBeInTheDocument();

    // New word starting with a different letter settles empty -> shows needMeaning after settling.
    fireEvent.change(wordInput, { target: { value: 'nada' } });
    expect(screen.queryByText(WORDS_WORDING.needMeaning)).toBeNull();
    resolveNada?.([]);
    await waitFor(() => {
      expect(screen.getByText(WORDS_WORDING.needMeaning)).toBeInTheDocument();
    });
  });

  it('keeps needMeaning visible when editing and clearing during a pending lookup then changing casing', async () => {
    let resolveGato: ((value: readonly DictionaryMeaning[]) => void) | undefined;
    const dict = new FakeWordDictionary({
      languageCode: 'es',
      onLookup: () =>
        new Promise<readonly DictionaryMeaning[]>((resolve) => {
          resolveGato = resolve;
        }),
    });

    const rig = addedRig({ dictionary: dict });
    render(
      withProvider(
        rig,
        <AddBoxSheetBody
          course={rig.course}
          progress={rig.progress}
          clock={rig.clock}
          clips={rig.clips}
          haptics={rig.haptics}
          phoneVoice={rig.phoneVoice}
          wordDictionary={rig.dictionary}
          close={() => undefined}
          onAdded={() => undefined}
          onSee={() => undefined}
        />,
      ),
    );

    const wordInput = await screen.findByTestId('add-word-field');
    fireEvent.change(wordInput, { target: { value: 'gato' } });
    expect(screen.queryByText(WORDS_WORDING.needMeaning)).toBeNull();

    // User types a meaning while lookup is still pending, then clears it.
    const meaningInput = screen.getByTestId('add-meaning-field');
    fireEvent.change(meaningInput, { target: { value: 'kitty' } });
    fireEvent.change(meaningInput, { target: { value: '' } });
    expect(screen.getByText(WORDS_WORDING.needMeaning)).toBeInTheDocument();

    // Changing casing keeps the same addedWordKey; needMeaning must stay visible.
    fireEvent.change(wordInput, { target: { value: 'Gato' } });
    expect(screen.getByText(WORDS_WORDING.needMeaning)).toBeInTheDocument();

    // Late resolution of the cancelled request does not autofill or hide needMeaning.
    resolveGato?.([{ headword: 'gato', meaning: 'cat' }]);
    await Promise.resolve();
    expect(screen.getByTestId('add-meaning-field')).toHaveValue('');
    expect(screen.getByText(WORDS_WORDING.needMeaning)).toBeInTheDocument();
  });

  it('falls back to WordSheet no-picture tile on image error and avoids duplicate h3 heading on pictured words', async () => {
    const rig = addedRig();
    renderWordsTab(rig);

    fireEvent.click(await screen.findByTestId('word-row:casa', undefined, { timeout: 5000 }));
    const sheet = await screen.findByTestId('word-sheet-body', undefined, { timeout: 5000 });
    // No duplicate h3 heading inside the sheet body.
    expect(within(sheet).queryByRole('heading', { level: 3, name: 'casa' })).toBeNull();

    const img = within(sheet).getByRole('img', { name: 'casa' });
    fireEvent.error(img);
    expect(
      await within(sheet).findByTestId('word-sheet-tile', undefined, { timeout: 5000 }),
    ).toHaveTextContent(WORDS_WORDING.noPictureYet);
  });

  it('renders WordsTab behind AddWordSheet on addWordRoute, shows notice on add, passes stageMax on See, and handles linesWith rejection', async () => {
    const dict = new FakeWordDictionary({
      languageCode: 'es',
      entries: {
        perro: [{ headword: 'perro', meaning: 'dog' }],
      },
    });
    const rig = addedRig({ dictionary: dict });
    rig.course.linesWith = () => Promise.reject(new Error('lines failed'));

    const { rerender } = render(
      withProvider(rig, <WordsScreen route={{ type: 'addWordRoute' }} stageMax={6} />),
    );

    // WordsTab is rendered underneath AddWordSheet.
    expect(await screen.findByTestId('word-row:casa')).toBeInTheDocument();
    expect(screen.getByTestId('add-word-sheet')).toBeInTheDocument();

    fireEvent.change(screen.getByTestId('add-word-field'), { target: { value: 'perro' } });
    await waitFor(() => {
      expect(screen.getByTestId('add-meaning-field')).toHaveValue('dog');
    });
    fireEvent.click(within(screen.getByTestId('add-submit')).getByRole('button'));

    // Notice appears on WordsTab and nav.back() is called.
    await waitFor(() => {
      expect(screen.getByTestId('words-notice')).toHaveTextContent('perro');
    });
    expect(rig.nav.backs).toBe(1);

    // Re-open addWordRoute and test See with stageMax=6 and linesWith rejection.
    rerender(withProvider(rig, <WordsScreen route={{ type: 'tabRoute', tab: 'words' }} stageMax={6} />));
    rerender(withProvider(rig, <WordsScreen route={{ type: 'addWordRoute' }} stageMax={6} />));
    fireEvent.change(await screen.findByTestId('add-word-field'), { target: { value: 'casa' } });
    fireEvent.click(within(screen.getByTestId('add-see')).getByRole('button'));

    const sheet = await screen.findByTestId('word-sheet-body');
    expect(within(sheet).getByTestId('word-sheet-dots-legend')).toHaveTextContent('6 dots');
  });

  it('shows Speaking and Reading done lines, actionable CTAs, and tappable due cards routing to speak/library', async () => {
    const rig = addedRig();
    rig.setCefr('A2');
    // Listening has 1 word due today (Start review), Speaking has 0 due today (1 later), Reading has 1 due today.
    rig.seedWord('casa', {
      ear: 1,
      due: -1,
      mouth: 1,
      mouthN: 1,
      mouthDue: 2,
      read: 1,
      readDue: -1,
    });
    renderWordsTab(rig);

    await screen.findByTestId('word-row:casa');
    expect(screen.getByTestId('words-review-button')).toBeInTheDocument();

    // Switch to Speaking: never shows Listening's Start review when Speaking due is 0.
    fireEvent.click(screen.getByRole('tab', { name: WORDS_WORDING.speaking }));
    expect(screen.queryByTestId('words-review-button')).toBeNull();
    expect(screen.getByTestId('words-review-done')).toHaveTextContent(WORDS_WORDING.reviewDone);
    const speakBtn = within(screen.getByTestId('words-speaking-button')).getByRole('button');
    expect(speakBtn).toHaveTextContent(WORDS_WORDING.practiceSpeaking);
    fireEvent.click(speakBtn);
    expect(rig.nav.routes).toContainEqual({ type: 'tabRoute', tab: 'speak' });

    // Switch to Reading: due card is tappable and routes to library; CTA is Practice reading.
    fireEvent.click(screen.getByRole('tab', { name: WORDS_WORDING.reading }));
    expect(screen.getByTestId('words-due-count')).toHaveTextContent('1');
    fireEvent.click(screen.getByTestId('words-due-card'));
    expect(rig.nav.routes).toContainEqual({ type: 'tabRoute', tab: 'library' });
    const readBtn = within(screen.getByTestId('words-reading-button')).getByRole('button');
    expect(readBtn).toHaveTextContent(WORDS_WORDING.practiceReading);
    fireEvent.click(readBtn);
    expect(rig.nav.routes.filter((r) => r.type === 'tabRoute' && r.tab === 'library')).toHaveLength(2);
  });

  it('gives Keep it solid priority, demotes Remove to outline, and scopes lang to the word in remove confirmation', async () => {
    const rig = addedRig();
    addAddedWord(
      rig.progress,
      makeAddedWord({ word: 'mesa', meaning: 'table', addedAt: rig.now }),
    );
    renderWordsTab(rig);

    fireEvent.click(await screen.findByTestId('word-row:mesa'));
    const sheet = await screen.findByTestId('word-sheet-body');
    fireEvent.click(within(sheet).getByTestId('word-sheet-remove'));

    const keepBtn = within(within(sheet).getByTestId('word-sheet-keep')).getByRole('button');
    const removeBtn = within(
      within(sheet).getByTestId('word-sheet-remove-confirm'),
    ).getByRole('button');
    expect(keepBtn).toHaveAttribute('data-look', 'text');
    expect(removeBtn).toHaveClass('noche-outline-button');

    const question = within(sheet).getByText(
      (_, node) => node?.tagName === 'P' && node.classList.contains('words-remove-confirm__question'),
    );
    expect(question).toHaveAttribute('lang', 'en');
    const wordSpan = within(question).getByText('mesa');
    expect(wordSpan).toHaveAttribute('lang', 'es');
  });

  it('scrolls TappableSentenceLine popover into view with auto behavior', async () => {
    const scrollIntoView = vi.fn();
    const originalDescriptor = Object.getOwnPropertyDescriptor(
      Element.prototype,
      'scrollIntoView',
    );
    Object.defineProperty(Element.prototype, 'scrollIntoView', {
      configurable: true,
      writable: true,
      value: scrollIntoView,
    });
    try {
      const dict = new FakeWordDictionary({
        languageCode: 'es',
        entries: {
          grande: [{ headword: 'grande', meaning: 'big' }],
        },
      });
      const rig = addedRig({ dictionary: dict });
      render(
        withProvider(
          rig,
          <TappableSentenceLine
            text="La casa grande."
            targetWord="casa"
            targetMeaning="house"
            language={rig.course.language}
            wordDictionary={dict}
            haptics={rig.haptics}
          />,
        ),
      );

      const btn = await screen.findByRole('button', { name: 'grande' });
      fireEvent.click(btn);
      expect(screen.getByTestId('word-tap-popover')).toBeInTheDocument();
      expect(scrollIntoView).toHaveBeenCalledWith({ block: 'nearest', behavior: 'auto' });
    } finally {
      if (originalDescriptor !== undefined) {
        Object.defineProperty(Element.prototype, 'scrollIntoView', originalDescriptor);
      } else {
        delete (Element.prototype as { scrollIntoView?: unknown }).scrollIntoView;
      }
    }
  });
});
