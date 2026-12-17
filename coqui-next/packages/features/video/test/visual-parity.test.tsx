import { fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { SPANISH, normalizeForLanguage } from '@coqui/contracts';
import { TranscriptCueList, cueScrollTop } from '../src/ui/TranscriptCueList.tsx';
import { TranscriptWordCard } from '../src/ui/TranscriptWordCard.tsx';
import { YouTubeThumbnail } from '../src/ui/YouTubeThumbnail.tsx';
import { computePortraitPlayerSize } from '../src/ui/player-size.ts';
import { WordLookup } from '../src/transcripts/word-lookup.ts';

describe('computePortraitPlayerSize (the Flutter pin rule)', () => {
  it('pins a phone at its natural 16:9 size', () => {
    expect(computePortraitPlayerSize({ width: 393, height: 852 })).toEqual({
      canPin: true,
      columnWidth: 393,
      playerWidth: 393,
      playerHeight: 221,
    });
  });

  it('caps the column at 720 and narrows the pinned player to 42% of the height', () => {
    expect(computePortraitPlayerSize({ width: 1280, height: 800 })).toEqual({
      canPin: true,
      columnWidth: 720,
      playerWidth: 597,
      playerHeight: 336,
    });
  });

  it('keeps a 480 wide column at its natural size', () => {
    const size = computePortraitPlayerSize({ width: 480, height: 800 });
    expect(size).toMatchObject({ canPin: true, columnWidth: 480, playerWidth: 480, playerHeight: 270 });
  });

  it('does not pin when less than 280 px is left under the header', () => {
    const size = computePortraitPlayerSize({ width: 400, height: 330 });
    expect(size.canPin).toBe(false);
    expect(size.playerWidth).toBe(400);
    expect(size.playerHeight).toBe(225);
    expect(computePortraitPlayerSize({ width: 400, height: 336 }).canPin).toBe(true);
  });

  it('asks for 220 more px while the keyboard is up', () => {
    expect(computePortraitPlayerSize({ width: 393, height: 852, keyboard: 300 }).canPin).toBe(true);
    expect(computePortraitPlayerSize({ width: 393, height: 852, keyboard: 500 }).canPin).toBe(false);
  });

  it('never makes the player smaller than 200 px on a side', () => {
    expect(computePortraitPlayerSize({ width: 300, height: 852 }).playerHeight).toBe(200);
  });
});

describe('YouTubeThumbnail', () => {
  it('tries again when the video id changes after a failed load', () => {
    const { rerender, container } = render(
      <YouTubeThumbnail videoId="aaaaaaaaaaa" width={80} height={45} testId="thumb" />,
    );
    fireEvent.error(screen.getByTestId('thumb'));
    expect(screen.queryByTestId('thumb')).not.toBeInTheDocument();
    expect(container.querySelector('svg')).not.toBeNull();

    rerender(<YouTubeThumbnail videoId="bbbbbbbbbbb" width={80} height={45} testId="thumb" />);
    expect(screen.getByTestId('thumb')).toBeInTheDocument();
  });
});

describe('transcript scrolling', () => {
  afterEach(() => {
    vi.unstubAllGlobals();
  });

  const lookup = new WordLookup({
    normalize: (value) => normalizeForLanguage(SPANISH, value),
    records: [],
  });
  const cues = [
    { startMs: 0, endMs: 1000, text: 'Hola ventana' },
    { startMs: 1000, endMs: 2000, text: 'Buenos días' },
  ];

  it('places the active line 30% of the spare height below the list top', () => {
    const list = document.createElement('div');
    const line = document.createElement('div');
    Object.defineProperty(list, 'clientHeight', { value: 260 });
    Object.defineProperty(line, 'offsetTop', { value: 400 });
    Object.defineProperty(line, 'offsetHeight', { value: 40 });
    expect(cueScrollTop(list, line)).toBe(400 - 0.3 * 220);
  });

  it('scrolls the list itself and never the page when the active line changes', () => {
    const scrolled: { readonly target: Element; readonly top: number | undefined }[] = [];
    const scrollTo = vi.fn(function scrollTo(this: Element, options?: ScrollToOptions | number) {
      scrolled.push({ target: this, top: typeof options === 'object' ? options.top : undefined });
    });
    Object.defineProperty(HTMLElement.prototype, 'scrollTo', { value: scrollTo, configurable: true });
    const intoView = vi.fn();
    Object.defineProperty(HTMLElement.prototype, 'scrollIntoView', {
      value: intoView,
      configurable: true,
    });
    const windowScroll = vi.fn();
    vi.stubGlobal('scrollTo', windowScroll);

    const props = {
      cues,
      lookup,
      selectedLineIndex: null,
      selectedWordIndex: null,
      onSeek: vi.fn(),
      onSelectWord: vi.fn(),
    };
    const { rerender } = render(<TranscriptCueList {...props} currentIndex={0} />);
    rerender(<TranscriptCueList {...props} currentIndex={1} />);

    const list = screen.getByTestId('transcript-list');
    expect(scrolled.length).toBeGreaterThanOrEqual(2);
    expect(scrolled.every((entry) => entry.target === list)).toBe(true);
    expect(intoView).not.toHaveBeenCalled();
    expect(windowScroll).not.toHaveBeenCalled();
  });

  it('seeks from the row and shows the time as plain text', () => {
    const onSeek = vi.fn();
    render(
      <TranscriptCueList
        cues={cues}
        lookup={lookup}
        currentIndex={0}
        selectedLineIndex={null}
        selectedWordIndex={null}
        onSeek={onSeek}
        onSelectWord={vi.fn()}
      />,
    );
    const time = screen.getByTestId('transcript-time-1');
    expect(time.tagName).toBe('SPAN');
    fireEvent.click(time);
    expect(onSeek).toHaveBeenCalledWith(1);
    fireEvent.keyDown(screen.getByTestId('transcript-line-0'), { key: 'Enter' });
    expect(onSeek).toHaveBeenLastCalledWith(0);
  });
});

describe('TranscriptWordCard', () => {
  it('scrolls itself into view, no further than it takes, when a word opens', () => {
    const intoView = vi.fn();
    Object.defineProperty(HTMLElement.prototype, 'scrollIntoView', {
      value: intoView,
      configurable: true,
    });
    const props = {
      meaning: null,
      keepState: 'notKept' as const,
      canKeep: true,
      askingMeaning: false,
      meaningMissing: false,
      meaningText: '',
      onClose: vi.fn(),
      onKeep: vi.fn(),
      onMeaningChange: vi.fn(),
    };
    const { rerender } = render(<TranscriptWordCard {...props} word="ventana" />);
    expect(intoView).toHaveBeenCalledTimes(1);
    expect(intoView).toHaveBeenLastCalledWith({ block: 'nearest', behavior: 'auto' });

    rerender(<TranscriptWordCard {...props} word="ventana" askingMeaning />);
    expect(intoView).toHaveBeenCalledTimes(2);
    expect(screen.getByTestId('transcript-card-meaning-field')).toBeInTheDocument();
  });
});
