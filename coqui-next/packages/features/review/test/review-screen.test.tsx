// @vitest-environment jsdom
import '@testing-library/jest-dom/vitest';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { NocheRoot } from '@coqui/ui';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ReviewScreen } from '../src/index';
import { rig } from './rig';

const imageUrl = (path: string) => `/${path}`;

afterEach(cleanup);

describe('the accessible review screen', () => {
  it('shows a close action if there is no Repaso for the selected course', () => {
    const close = vi.fn();
    render(<NocheRoot><ReviewScreen services={null} onClose={close} /></NocheRoot>);
    expect(screen.getByText('Review is unavailable right now.')).toBeVisible();
    fireEvent.click(screen.getByRole('button', { name: 'Close review' }));
    expect(close).toHaveBeenCalledOnce();
  });

  it('keeps picture choices visible and disabled through the prompt, then reveals a localized line and Next', async () => {
    const { answer, clipPlayer, services } = rig({ count: 1 });
    clipPlayer.outcomes.push('pending');
    const close = vi.fn();
    const { container } = render(<NocheRoot><ReviewScreen services={services} onClose={close} imageUrl={imageUrl} /></NocheRoot>);
    fireEvent.click(screen.getByTestId('review-start-disc'));
    const first = await screen.findByRole('button', { name: 'Picture 1' });
    const instructions = [...container.querySelectorAll('.rv-instruction .rv-sizer')]
      .map((element) => element.getAttribute('data-text'));
    expect(instructions).toHaveLength(7);
    expect(new Set(instructions).size).toBe(instructions.length);
    expect(instructions).toContain('Listen. Say the word back.');
    const second = screen.getByRole('button', { name: 'Picture 2' });
    expect(first).toBeVisible();
    expect(second).toBeVisible();
    expect(first).toBeDisabled();
    expect(second).toBeDisabled();
    expect(screen.queryByRole('button', { name: 'Next' })).not.toBeInTheDocument();
    expect(within(screen.getByTestId('reveal')).queryByText(/libro/i)).not.toBeInTheDocument();
    fireEvent.click(first);
    expect(answer).not.toHaveBeenCalled();
    await waitFor(() => { expect(clipPlayer.calls.some((call) => call.kind === 'play')).toBe(true); });
    const playing = clipPlayer.calls.find((call) => call.kind === 'play');
    if (!playing || playing.kind !== 'play') throw new Error('Expected pending prompt');
    playing.finish();
    await waitFor(() => { expect(first).toBeEnabled(); });
    const correct = [first, second].find((button) =>
      button.querySelector('img')?.getAttribute('src')?.endsWith('/libro.png'));
    const wrong = [first, second].find((button) => button !== correct);
    if (!correct || !wrong) throw new Error('Expected two dedicated pictures');
    fireEvent.click(wrong);
    expect(correct).toHaveAccessibleName(/touch to correct/i);
    expect(screen.queryByRole('button', { name: 'Next' })).not.toBeInTheDocument();
    fireEvent.click(correct);
    const line = screen.getByTestId('reveal').querySelector('p');
    expect(line).toHaveAttribute('lang', 'es');
    expect(line).toHaveAttribute('translate', 'no');
    expect(line).toHaveTextContent('Mira libro.');
    expect(screen.getByRole('button', { name: 'Next' })).toBeEnabled();
    expect(answer).toHaveBeenCalledOnce();
    fireEvent.click(screen.getByRole('button', { name: 'Next' }));
    await waitFor(() => { expect(screen.getAllByRole('button', { name: /picture/i })).toHaveLength(2); });
    await waitFor(() => { expect(screen.getByRole('button', { name: 'Picture 1' })).toBeEnabled(); });
    const returnedRight = screen.getAllByRole('button', { name: /picture/i }).find((button) =>
      button.querySelector('img')?.getAttribute('src')?.endsWith('/libro.png'));
    if (!returnedRight) throw new Error('Expected the returned dedicated picture');
    fireEvent.click(returnedRight);
    fireEvent.click(screen.getByRole('button', { name: 'Next' }));
    expect(await screen.findByRole('heading', { name: 'Coming back soon' })).toBeVisible();
    expect(screen.getByTestId('review-end-action')).toBeVisible();
    fireEvent.click(screen.getByRole('button', { name: 'Back to Palabras' }));
    expect(close).toHaveBeenCalledOnce();
    expect(answer).toHaveBeenCalledOnce();
  });

  it('hides the pulse and level bars on mute while playback still gates replay', async () => {
    const { clipPlayer, services } = rig({ count: 1 });
    const { container } = render(<NocheRoot><ReviewScreen services={services} onClose={vi.fn()} imageUrl={imageUrl} /></NocheRoot>);
    fireEvent.click(screen.getByTestId('review-start-disc'));
    const replay = await screen.findByRole('button', { name: 'Replay prompt' });
    await waitFor(() => { expect(replay).toBeEnabled(); });
    clipPlayer.outcomes.push('pending');
    fireEvent.click(replay);
    await waitFor(() => { expect(clipPlayer.calls.filter((call) => call.kind === 'play')).toHaveLength(2); });
    expect(screen.getByRole('button', { name: 'Playing prompt' })).toBeDisabled();
    expect(container.querySelector('.rv-pulse')).toBeInTheDocument();
    expect(container.querySelector('.rv-level[data-playing]')).toBeInTheDocument();

    fireEvent.click(screen.getByRole('button', { name: 'Mute sound' }));
    expect(screen.getByRole('button', { name: 'Replay prompt' })).toBeDisabled();
    expect(container.querySelector('.rv-pulse')).not.toBeInTheDocument();
    expect(container.querySelector('.rv-level[data-playing]')).not.toBeInTheDocument();

    fireEvent.click(screen.getByRole('button', { name: 'Unmute sound' }));
    expect(screen.getByRole('button', { name: 'Playing prompt' })).toBeDisabled();
    expect(container.querySelector('.rv-pulse')).toBeInTheDocument();
    const playback = clipPlayer.calls.findLast((call) => call.kind === 'play');
    if (!playback || playback.kind !== 'play') throw new Error('Expected a pending replay');
    playback.finish();
    await waitFor(() => { expect(replay).toBeEnabled(); });
  });

  it('releases a pending prompt on unmount and records early-exit time once', async () => {
    const { answer, clock, clipPlayer, minutes, services } = rig({ count: 1 });
    clipPlayer.outcomes.push('pending');
    const view = render(<NocheRoot><ReviewScreen services={services} onClose={vi.fn()} imageUrl={imageUrl} /></NocheRoot>);
    fireEvent.click(screen.getByTestId('review-start-disc'));
    await waitFor(() => { expect(clipPlayer.calls.some((call) => call.kind === 'play')).toBe(true); });
    clock.advance(3_000);
    view.unmount();
    await waitFor(() => { expect(clipPlayer.calls).toContainEqual({ kind: 'stop' }); });
    expect(minutes).toHaveBeenCalledExactlyOnceWith(0.05);
    expect(answer).not.toHaveBeenCalled();
  });
});
