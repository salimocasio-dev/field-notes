// @vitest-environment jsdom
import '@testing-library/jest-dom/vitest';
import { makeAddedWord, SPANISH } from '@coqui/contracts';
import { NocheRoot } from '@coqui/ui';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { Dashes } from '../src/dashes';
import { EndRow } from '../src/end-view';
import type { BuildItem, ChoiceItem, MatchItem, ReviewItem, SayItem } from '../src/items';
import { ReviewScreen } from '../src/index';
import { revealOf } from '../src/round';
import type { ReviewSummaryRow } from '../src/session';
import { rig, START } from './rig';

const imageUrl = (path: string) => `/${path}`;

afterEach(cleanup);

function show(services: ReturnType<typeof rig>['services'], extra: { onAddWord?: () => void } = {}) {
  return render(<NocheRoot><ReviewScreen services={services} onClose={vi.fn()} imageUrl={imageUrl} {...extra} /></NocheRoot>);
}

/** Answers the scored ¿Cuál? rounds, right, and goes on: the dashes fill. */
async function playScored(count: number): Promise<void> {
  for (let round = 0; round < count; round++) {
    await waitFor(() => { expect(screen.getByRole('button', { name: 'Picture 1' })).toBeEnabled(); });
    const right = screen.getAllByRole('button', { name: /^Picture/ }).find((button) =>
      !button.querySelector('img')?.getAttribute('src')?.endsWith('/other.png'));
    if (!right) throw new Error('Expected a right picture');
    fireEvent.click(right);
    fireEvent.click(await screen.findByRole('button', { name: 'Next' }));
  }
}

describe('the dashes', () => {
  it('mark each word: right, wrong, skipped, or still to come, with the current one lit', () => {
    const { container } = render(<Dashes marks={['right', 'wrong', 'skipped', 'pending']} current={3} />);
    const dashes = [...container.querySelectorAll('li')];
    expect(dashes.map((dash) => dash.dataset['mark'])).toEqual(['right', 'wrong', 'skipped', 'pending']);
    expect(dashes.map((dash) => dash.hasAttribute('data-current'))).toEqual([false, false, false, true]);
    expect(dashes[0]?.querySelector('.rv-dash-fill')).not.toBeNull();
    expect(dashes[1]?.querySelector('.rv-dash-fill')).toBeNull();
    expect(screen.getByRole('list', { name: 'Review progress' })).not.toHaveAttribute('data-dense');
  });

  it('go dense above 24 segments', () => {
    const { container } = render(<Dashes marks={Array.from({ length: 25 }, () => 'pending' as const)} current={null} />);
    expect(container.querySelectorAll('li')).toHaveLength(25);
    expect(screen.getByRole('list', { name: 'Review progress' })).toHaveAttribute('data-dense');
  });

  it('are all grey on the start screen, one for each planned word, and fill as the words are answered', async () => {
    const { services } = rig({ count: 4 });
    show(services);
    const list = await screen.findByRole('list', { name: 'Review progress' });
    expect([...list.querySelectorAll('li')].map((dash) => dash.dataset['mark'])).toEqual(['pending', 'pending', 'pending', 'pending']);
    fireEvent.click(screen.getByTestId('review-start-disc'));
    await playScored(1);
    await waitFor(() => {
      expect(screen.getByRole('list', { name: 'Review progress' }).querySelector('li')).toHaveAttribute('data-mark', 'right');
    });
  });
});

describe('the start screen', () => {
  it('says how many words are due when more are due than one review takes', async () => {
    const { services } = rig({ count: 12 });
    show(services);
    expect(await screen.findByText('12 words are due today. One review takes up to 10.')).toBeVisible();
    expect(screen.getByRole('heading', { name: 'Review' })).toBeVisible();
    expect(screen.queryByTestId('review-start-card')).not.toBeInTheDocument();
  });

  it('keeps that line out when every due word fits', async () => {
    const { services } = rig({ count: 4 });
    show(services);
    await screen.findByTestId('review-start-disc');
    expect(screen.queryByText(/are due today/)).not.toBeInTheDocument();
  });

  it('lists at most three words in the card, with the meaning, the badge and how many more', async () => {
    const { progress, services } = rig({ count: 0 });
    for (const word of ['zapato', 'parcha', 'mango', 'china', 'guagua']) {
      progress.addAddedWord(makeAddedWord({ word, meaning: 'meaning of ' + word, addedAt: START }));
    }
    show(services);
    const card = await screen.findByTestId('review-start-card');
    expect(within(card).getByRole('heading', { name: 'IN THIS REVIEW' })).toBeVisible();
    expect(within(card).getAllByRole('listitem')).toHaveLength(3);
    expect(within(card).getAllByText('You added this')).toHaveLength(3);
    expect(within(card).getByText(/^and \d+ more words?$/)).toBeVisible();
  });
});

describe('nothing to review', () => {
  it('goes back to the words tab by its course name when words cannot be added', async () => {
    const { services } = rig({ count: 0 });
    show(services);
    expect(await screen.findByText('Nothing to review yet.')).toBeVisible();
    expect(screen.getByText('Play in the Town to meet your first words.')).toBeVisible();
    expect(within(screen.getByTestId('review-empty-back-button')).getByRole('button', { name: `Back to ${SPANISH.tabNames.words}` })).toBeVisible();
  });

  it('offers a word to add, with its note, where words can be added', async () => {
    const { services } = rig({ count: 0 });
    const add = vi.fn();
    show(services, { onAddWord: add });
    const button = await screen.findByRole('button', { name: 'Add a word' });
    expect(screen.getByText('A word you add goes straight into Repaso and comes back today.')).toBeVisible();
    fireEvent.click(button);
    expect(add).toHaveBeenCalledOnce();
  });
});

describe("Can't speak now", () => {
  it('stands in the Next slot, skips on the spot, never answers, and goes once the turn is over', async () => {
    const { answer, services } = rig({ count: 6, kind: 2 });
    show(services);
    fireEvent.click(await screen.findByTestId('review-start-disc'));
    await playScored(3);
    const slot = await screen.findByTestId('next-slot');
    const skip = await within(slot).findByRole('button', { name: "Can't speak now" });
    expect(within(slot).queryByRole('button', { name: 'Next' })).not.toBeInTheDocument();
    const answered = answer.mock.calls.length;
    fireEvent.click(skip);
    await waitFor(() => { expect(within(screen.getByTestId('next-slot')).queryByRole('button', { name: "Can't speak now" })).not.toBeInTheDocument(); });
    expect(answer.mock.calls).toHaveLength(answered);
  });
});

describe('the word speakers of ¿Qué oyes?', () => {
  const hear = (word: string): ChoiceItem => ({
    kind: 'hear', word, text: `veo ${word}`, clip: { id: 'sentence' },
    choices: [{ label: 'gato', speaker: { id: 'c1' } }, { label: 'perro', speaker: { id: 'c2' } }, { label: 'luna', speaker: { id: 'c3' } }], answer: 0,
  });

  it('are enabled while the round is asked and silent, and disabled once it is answered', async () => {
    const { services } = rig({ count: 6, override: { selectBonus: (_planner, targets) => (targets[0] ? hear(targets[0].word) : null) } });
    show(services);
    fireEvent.click(await screen.findByTestId('review-start-disc'));
    await playScored(3);
    const plays = await screen.findAllByRole('button', { name: /^Play (gato|perro|luna)$/ });
    expect(plays).toHaveLength(3);
    await waitFor(() => { for (const play of plays) expect(play).toBeEnabled(); });
    fireEvent.click(screen.getByRole('button', { name: 'gato' }));
    await screen.findByRole('button', { name: 'Next' });
    for (const play of screen.getAllByRole('button', { name: /^Play (gato|perro|luna)$/ })) expect(play).toBeDisabled();
  });
});

describe('the reveal', () => {
  const choice = (kind: ChoiceItem['kind']): ChoiceItem => ({
    kind, word: 'libro', text: 'Mira libro.', clip: { id: 'a' }, choices: [{ label: 'a' }, { label: 'b' }], answer: 0,
  });
  const build: BuildItem = { kind: 'build', word: 'libro', text: 'Mira libro.', clip: { id: 'a' }, order: ['Mira', 'libro'], pool: ['libro', 'Mira'] };
  const match: MatchItem = { kind: 'match', words: ['a', 'b'], clips: [{ id: 'a' }, { id: 'b' }], order: [0, 1] };
  const say = { kind: 'say', word: 'libro', text: 'Mira libro.', clip: { id: 'a' }, wordAlone: false } as unknown as SayItem;

  it('lights the word in ¿Cuál? and ¿Qué oyes?, shows the sentence plain in Arma la frase and ¿Dónde?, and shows nothing else', () => {
    const rule = (item: ReviewItem) => revealOf(item);
    expect(rule(choice('cual'))).toEqual({ text: 'Mira libro.', word: 'libro' });
    expect(rule(choice('hear'))).toEqual({ text: 'Mira libro.', word: 'libro' });
    expect(rule(build)).toEqual({ text: 'Mira libro.', word: null });
    expect(rule(choice('where'))).toEqual({ text: 'Mira libro.', word: null });
    expect(rule(choice('meaning'))).toBeNull();
    expect(rule(match)).toBeNull();
    expect(rule(say)).toBeNull();
  });
});

describe('the end screen rows', () => {
  const row = (change: Partial<ReviewSummaryRow> & { word?: string; own?: boolean; added?: boolean; meaning?: string | null }): ReviewSummaryRow => {
    const { word = 'libro', own = false, added = false, meaning = null, ...rest } = change;
    return {
      target: { word, recordKey: word, added, own, meaning },
      ok: true, ms: 0, previousStage: 1, stage: 2, item: { kind: 'cual', word, text: 'x', clip: { id: 'a' }, choices: [], answer: 0 },
      clip: { id: 'a' }, text: 'Mira libro.', days: 3, picture: 'word_assets/libro.png', ...rest,
    };
  };
  const draw = (value: ReviewSummaryRow) => render(
    <NocheRoot><ul><EndRow row={value} language={SPANISH} stageMax={4} delay={0} replay={vi.fn()} /></ul></NocheRoot>,
  );

  it('shows the sentence when it differs from the word, when it comes back, a speaker and a stage bar, and no picture', () => {
    const { container } = draw(row({}));
    expect(screen.getByText('libro')).toBeVisible();
    expect(screen.getByText('Mira libro.')).toBeVisible();
    expect(screen.getByText('back in 3 days')).toBeVisible();
    expect(screen.getByRole('img', { name: 'Stage 2 of 4' })).toBeInTheDocument();
    expect(container.querySelector('img')).toBeNull();
  });

  it('keeps the sentence out when it is only the word, and says what a word of his own means instead', () => {
    draw(row({ text: 'libro', own: true, meaning: 'book' }));
    expect(screen.getAllByText('libro')).toHaveLength(1);
    expect(screen.getByText('book')).toBeVisible();
  });

  it('keeps a meaning out when there is a sentence, and shows "You added this" for an added word', () => {
    draw(row({ own: true, added: true, meaning: 'book' }));
    expect(screen.queryByText('book')).not.toBeInTheDocument();
    expect(screen.getByText('You added this')).toBeVisible();
  });

  it('plays its sentence when pressed', () => {
    const replay = vi.fn();
    const value = row({});
    render(<NocheRoot><ul><EndRow row={value} language={SPANISH} stageMax={4} delay={0} replay={replay} /></ul></NocheRoot>);
    fireEvent.click(screen.getByRole('button'));
    expect(replay).toHaveBeenCalledWith(value);
  });
});
