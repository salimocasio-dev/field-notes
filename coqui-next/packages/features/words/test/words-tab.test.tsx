import {
  addAddedWord,
  makeAddedWord,
  type AppRoute,
  type ClipInfo,
  type HeardLine,
} from '@coqui/contracts';
import { FakeClock } from '@coqui/testing';
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';
import {
  RepasoData,
  WORDS_WORDING,
  WordPictureIndex,
  WordsScreen,
  WordsTab,
  wordsModule,
} from '../src/index.ts';
import {
  addedRig,
  ARABIC,
  FakeWordDictionary,
  makeClip,
  makePair,
  makePlace,
  makeRepasoSentence,
  makeRepasoWord,
  makeWordPicture,
  Rig,
  TestCourseCatalog,
  withProvider,
} from './support.tsx';

function renderWordsTab(rig: Rig) {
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
});
