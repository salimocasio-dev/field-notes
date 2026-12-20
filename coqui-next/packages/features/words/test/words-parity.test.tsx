import { addAddedWord, makeAddedWord } from '@coqui/contracts';
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';
import { AddBoxSheetBody, RepasoData, WORDS_WORDING, WordsTab } from '../src/index.ts';
import {
  chartBarHeight,
  NocheBarChart,
  NocheSectionLabel,
  NocheSegmented,
  WordPicture,
  WordTag,
} from '../src/word-parts.tsx';
import { skillFollowSide } from '../src/motion.ts';
import {
  ARABIC,
  addedRig,
  makePair,
  makeRepasoWord,
  Rig as TestRig,
  TestCourseCatalog,
  withProvider,
  type Rig,
} from './support.tsx';

const css = readFileSync(resolve(process.cwd(), 'src/words.css'), 'utf8');

/** The declarations of the rule whose selector is exactly `selector`. */
function rule(selector: string): string {
  const escaped = selector.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const match = new RegExp(`(?:^|\\n)${escaped}\\s*\\{([^}]*)\\}`).exec(css);
  if (match?.[1] === undefined) throw new Error(`no CSS rule for ${selector}`);
  return match[1];
}

function renderTab(rig: Rig) {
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

describe('NocheBarChart (Flutter NocheBarChart, values shown)', () => {
  const items = [
    { label: 'Today', value: 8, highlighted: true },
    { label: 'Tomorrow', value: 0 },
    { label: '3 days', value: 1 },
    { label: 'This week', value: 4 },
    { label: 'Later', value: 2 },
  ];

  it('draws no bar for zero, 96 for the largest value and at least 12 for a small one', () => {
    expect(chartBarHeight(0, 8)).toBe(0);
    expect(chartBarHeight(-3, 8)).toBe(0);
    expect(chartBarHeight(5, 0)).toBe(0);
    expect(chartBarHeight(8, 8)).toBe(96);
    expect(chartBarHeight(1, 8)).toBeGreaterThanOrEqual(12);
    expect(chartBarHeight(1, 8)).toBeLessThan(chartBarHeight(4, 8));

    render(<NocheBarChart items={items} semanticLabel="chart" />);
    const bars = screen.getAllByTestId('words-chart-bar');
    expect(bars).toHaveLength(4);
    expect(bars.map((bar) => Number(bar.dataset['height']))).toEqual([
      96,
      12 + (1 / 8) * 84,
      12 + (4 / 8) * 84,
      12 + (2 / 8) * 84,
    ]);
  });

  it('colours only the highlighted bar and value with the listening (blue) colour, the orange being kept for the one next action, and keeps the image role', () => {
    render(<NocheBarChart items={items} semanticLabel="Words coming back" />);
    expect(screen.getByRole('img', { name: 'Words coming back' })).toBeInTheDocument();
    const bars = screen.getAllByTestId('words-chart-bar');
    expect(bars[0]).toHaveClass('words-chart__bar--today');
    expect(bars[1]).not.toHaveClass('words-chart__bar--today');
    expect(screen.getByText('8')).toHaveClass('words-chart__value--today');
    expect(screen.getByText('4')).not.toHaveClass('words-chart__value--today');

    expect(rule('.words-chart__bar--today')).toContain('var(--noche-listening)');
    expect(rule('span.words-chart__value--today')).toContain('var(--noche-listening)');
    expect(rule('span.words-chart__label--today')).toContain('var(--noche-text)');
    expect(rule('.words-chart')).not.toMatch(/border|background|padding/);
    expect(rule('.words-chart')).toContain('block-size: 144px');
  });
});

describe('NocheSegmented (Flutter NocheSegmented)', () => {
  const options = [
    { value: 'a', label: 'Listening' },
    { value: 'b', label: 'Speaking' },
    { value: 'c', label: 'Reading' },
  ];

  it('moves one thumb to the selected slot and keeps tab semantics', () => {
    const { rerender } = render(
      <NocheSegmented options={options} selected="a" onChanged={() => undefined} semanticLabel="Skill" />,
    );
    const thumb = screen.getByTestId('words-segmented-thumb');
    expect(thumb.style.getPropertyValue('--words-seg-i')).toBe('0');
    expect(thumb.style.getPropertyValue('--words-seg-n')).toBe('3');
    rerender(
      <NocheSegmented options={options} selected="c" onChanged={() => undefined} semanticLabel="Skill" />,
    );
    expect(screen.getByTestId('words-segmented-thumb').style.getPropertyValue('--words-seg-i')).toBe('2');
    expect(screen.getAllByTestId('words-segmented-thumb')).toHaveLength(1);

    const tabs = screen.getAllByRole('tab');
    expect(tabs.map((tab) => tab.getAttribute('aria-selected'))).toEqual(['false', 'false', 'true']);
    expect(tabs.map((tab) => tab.tabIndex)).toEqual([-1, -1, 0]);
    expect(tabs[2]).toHaveClass('noche-type-button-strong');
    expect(tabs[0]).toHaveClass('noche-type-button');
  });

  it('draws unselected labels in the text colour, not the label colour', () => {
    expect(rule('.words-segmented__tab')).toContain('color: var(--noche-text)');
    expect(rule('.words-segmented__tab')).not.toContain('--noche-label');
    expect(rule('.words-segmented__tab[aria-selected="true"]')).toContain('color: var(--noche-ground)');
    expect(rule('.words-segmented')).toContain('border-radius: 28px');
    expect(rule('.words-segmented')).not.toMatch(/\bgap\b/);
  });
});

describe('small parts', () => {
  it('draws the section label in the label type and label colour', () => {
    render(
      <>
        <NocheSectionLabel text="Chart" />
        <NocheSectionLabel text="Heard in" bottomGap={12} />
      </>,
    );
    const [chart, sheet] = screen.getAllByRole('heading', { level: 2 });
    expect(chart).toHaveClass('noche-type-label');
    expect(chart?.style.marginBlockEnd).toBe('');
    expect(sheet?.style.marginBlockEnd).toBe('12px');
    expect(rule('.words-section-label')).toContain('color: var(--noche-label)');
    expect(rule('.words-section-label')).toContain('margin-block: 0 16px');
  });

  it('draws the tag in normal case with no tracking and radius 12', () => {
    render(<WordTag label="You added this" />);
    expect(screen.getByText('You added this').parentElement).toHaveClass('words-tag');
    const tag = rule('span.words-tag');
    expect(tag).toContain('text-transform: none');
    expect(tag).toContain('letter-spacing: 0');
    expect(tag).toContain('border-radius: 12px');
  });

  it('hides the picture frame when the image fails, and renders nothing for a bad path', () => {
    const { container, rerender } = render(<WordPicture path="word_assets/casa.png" />);
    const img = container.querySelector('img');
    expect(img).not.toBeNull();
    if (img !== null) fireEvent.error(img);
    expect(container.querySelector('img')).toBeNull();
    expect(container.querySelector('.words-picture-frame--large')).toBeNull();
    rerender(<WordPicture path="../secret.png" />);
    expect(container.querySelector('.words-picture-frame--large')).toBeNull();
  });

  it('compacts empty 0-word charts, removes inline token padding, and fades scroll body bottom edge', () => {
    render(
      <NocheBarChart
        items={[
          { label: 'Today', value: 0, highlighted: true },
          { label: 'Tomorrow', value: 0 },
        ]}
        semanticLabel="empty chart"
      />,
    );
    expect(screen.getByRole('img', { name: 'empty chart' })).toHaveClass('words-chart--empty');
    expect(rule('.words-chart--empty')).toContain('block-size: auto');
    expect(rule('.words-tappable-token')).toContain('padding-inline: 0');
    expect(rule('.words-body::after')).toContain('linear-gradient(to bottom, transparent, var(--noche-ground))');
  });

  it('follows from the end when moving forward and from the start when moving back', () => {
    expect(skillFollowSide('listening', 'speaking')).toBe('end');
    expect(skillFollowSide('speaking', 'listening')).toBe('start');
  });

  it('puts motion only under no-preference', () => {
    const outside = css.slice(0, css.indexOf('@media (prefers-reduced-motion: no-preference)'));
    expect(outside).not.toMatch(/\n\s*(transition|animation)[a-z-]*:/);
  });

  it('keeps every press or hover transform inside the no-preference media block', () => {
    const stripped = css.replace(/\/\*[\s\S]*?\*\//g, '');
    const open: string[] = [];
    const found: { readonly selector: string; readonly gated: boolean }[] = [];
    let head = '';
    let body = '';
    let inBody = false;
    for (const char of stripped) {
      if (char === '{') {
        open.push(head.trim());
        head = '';
        inBody = true;
        body = '';
      } else if (char === '}') {
        const selector = open.pop() ?? '';
        if (inBody && /(^|[\s;])transform\s*:/.test(body)) {
          found.push({
            selector,
            gated: open.some((entry) => /prefers-reduced-motion:\s*no-preference/.test(entry)),
          });
        }
        inBody = false;
        body = '';
        head = '';
      } else if (inBody) {
        body += char;
      } else {
        head += char;
      }
    }
    const presses = found.filter(({ selector }) => /:(active|hover)/.test(selector));
    expect(presses.length).toBeGreaterThan(0);
    expect(presses.filter(({ gated }) => !gated)).toEqual([]);
    expect(presses.map(({ selector }) => selector)).toContain('.words-disc-button:active');
  });
});

describe('Words tab layout (Flutter Column: scroll area with notice overlay, then footer)', () => {
  it('keeps the footer outside the scroll area and the notice in the body overlay', async () => {
    const rig = addedRig({ zapatoInCourse: true });
    rig.phoneVoice.supportedLocales.add('es-US');
    renderTab(rig);

    await screen.findByTestId('word-row:casa');
    const root = screen.getByTestId('words-tab');
    const body = root.querySelector('.words-body');
    const scroll = root.querySelector('.words-scroll');
    const footer = root.querySelector('.words-footer');
    expect(body).not.toBeNull();
    expect(scroll?.parentElement).toBe(body);
    expect(footer?.parentElement).toBe(root);
    expect(scroll?.contains(footer ?? null)).toBe(false);
    expect(footer?.querySelector('[data-testid="words-review-button"], [data-testid="words-practice-button"], [data-testid="words-review-done"]')).not.toBeNull();

    fireEvent.click(within(screen.getByTestId('words-add-pill')).getByRole('button'));
    fireEvent.change(await screen.findByTestId('add-word-field'), { target: { value: 'zapato' } });
    fireEvent.click(within(screen.getByTestId('add-submit')).getByRole('button'));

    const notice = await screen.findByTestId('words-notice');
    expect(notice).toHaveAttribute('role', 'status');
    expect(notice.parentElement).toBe(body);
    expect(scroll?.contains(notice)).toBe(false);
    const overlay = rule('.words-notice');
    expect(overlay).toContain('position: absolute');
    expect(overlay).toContain('pointer-events: none');
    expect(overlay).toContain('inset-block-end: 8px');
    expect(overlay).not.toContain('margin');
  });

  it('draws the empty list text 16px from the edge, outside the section padding', async () => {
    const rig = addedRig();
    renderTab(rig);
    await screen.findByTestId('word-row:casa');
    fireEvent.click(screen.getByRole('tab', { name: WORDS_WORDING.speaking }));
    const empty = await screen.findByText(WORDS_WORDING.emptySpeaking);
    expect(empty).toHaveClass('words-empty');
    expect(empty.closest('.words-section')).toBeNull();
    expect(rule('.words-empty')).toContain('margin: 0');
    expect(rule('.words-empty')).toContain('padding: 16px');
  });

  it('slides the list in only after a skill change', async () => {
    const rig = addedRig();
    renderTab(rig);
    await screen.findByTestId('word-row:casa');
    expect(screen.getByTestId('words-list').className).not.toContain('follow');
    fireEvent.click(screen.getByRole('tab', { name: WORDS_WORDING.speaking }));
    expect(screen.getByTestId('words-list')).toHaveClass('words-list--follow-end');
    fireEvent.click(screen.getByRole('tab', { name: WORDS_WORDING.listening }));
    expect(screen.getByTestId('words-list')).toHaveClass('words-list--follow-start');
  });

  it('uses the listening (blue) colour, the orange being kept for the one next action for the due count, the due line and the caret', () => {
    expect(rule('.words-due-card__count')).toContain('var(--noche-listening)');
    expect(rule('.words-row__due--today')).toContain('var(--noche-listening)');
    expect(rule('.words-field')).toContain('caret-color: var(--noche-listening)');
  });
});

describe('Add box (no course direction on the body)', () => {
  it('has no dir wrapper, while the word field keeps the course direction', () => {
    const rig = addedRig();
    const { container } = render(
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
    const body = container.querySelector('.words-add-body');
    expect(body).not.toBeNull();
    expect(body?.hasAttribute('dir')).toBe(false);
    expect(screen.getByTestId('add-word-field')).toHaveAttribute('dir', 'ltr');
  });

  it('shows the meaning of a known word as English, left to right', async () => {
    const rig = addedRig({ zapatoInCourse: true });
    const { container } = render(
      withProvider(
        rig,
        <AddBoxSheetBody
          course={rig.course}
          progress={rig.progress}
          clock={rig.clock}
          clips={rig.clips}
          haptics={rig.haptics}
          close={() => undefined}
          onAdded={() => undefined}
          onSee={() => undefined}
        />,
      ),
    );
    fireEvent.change(screen.getByTestId('add-word-field'), { target: { value: 'zapato' } });
    const meaning = await screen.findByText('shoe');
    expect(meaning).toHaveAttribute('dir', 'ltr');
    expect(container.querySelector('.words-add-card-main > .words-tag')).not.toBeNull();
  });
});

describe('Add box in an Arabic course', () => {
  it('keeps the English meaning of a known word left to right', async () => {
    const course = new TestCourseCatalog({
      language: ARABIC,
      pairs: [makePair('أين')],
      repaso: new RepasoData([], [makeRepasoWord({ word: 'أين', meaning: 'Where?' })]),
    });
    const rig = new TestRig({ course });
    render(
      withProvider(
        rig,
        <AddBoxSheetBody
          course={rig.course}
          progress={rig.progress}
          clock={rig.clock}
          clips={rig.clips}
          haptics={rig.haptics}
          close={() => undefined}
          onAdded={() => undefined}
          onSee={() => undefined}
        />,
      ),
    );
    fireEvent.change(screen.getByTestId('add-word-field'), { target: { value: 'أين' } });
    const meaning = await screen.findByText('Where?');
    expect(meaning).toHaveAttribute('dir', 'ltr');
    expect(meaning).toHaveAttribute('lang', 'en');
  });
});

describe('Word sheet spacing', () => {
  it('lays out Means, Ear and Mouth rows without a stack gap and gives the Means label 72px', async () => {
    const rig = addedRig();
    addAddedWord(
      rig.progress,
      makeAddedWord({ word: 'mesa', meaning: 'table', sentence: 'La mesa.', addedAt: rig.now }),
    );
    renderTab(rig);
    fireEvent.click(await screen.findByTestId('word-row:mesa'));
    const sheet = await screen.findByTestId('word-sheet-body');
    await waitFor(() => {
      expect(within(sheet).getByText(WORDS_WORDING.sheetMeaningNote)).toBeInTheDocument();
    });
    expect(rule('.words-sheet-stack')).not.toMatch(/\bgap\b/);
    expect(rule('.words-meaning-block')).toContain('padding-block: 4px 16px');
    expect(rule('.words-sheet-row--means .words-sheet-row__label')).toContain('inline-size: 72px');
    expect(sheet.querySelector('.words-sheet-legend')).toHaveClass('noche-type-body-small');
    expect(sheet.querySelectorAll('.words-sheet-section').length).toBeGreaterThanOrEqual(1);
  });
});
