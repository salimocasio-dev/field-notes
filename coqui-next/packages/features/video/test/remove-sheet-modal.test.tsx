import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, it } from 'vitest';
import {
  TranscriptStore,
  VIDEO_WORDING,
  VideoScreen,
  createPrefixedKeyValueStore,
} from '../src/index.ts';
import { FakeVideoPlayerPort, createFakeServices } from './helpers/fakes.ts';

function setViewport(width: number, height: number): void {
  Object.defineProperty(window, 'innerWidth', { value: width, configurable: true });
  Object.defineProperty(window, 'innerHeight', { value: height, configurable: true });
  act(() => {
    window.dispatchEvent(new Event('resize'));
  });
}

async function openPinnedSheet() {
  const { services } = createFakeServices();
  const store = new TranscriptStore(createPrefixedKeyValueStore(services.keyValueStore));
  await store.save('LtCorVH5ukU', 'WEBVTT\n\n00:00.000 --> 00:05.000\nHola ventana.\n');
  render(
    <VideoScreen
      services={services}
      videoId="LtCorVH5ukU"
      player={() => new FakeVideoPlayerPort()}
      personalUseTranscripts
    />,
  );
  const trigger = await screen.findByTestId('transcript-remove');
  trigger.focus();
  fireEvent.click(trigger);
  await screen.findByTestId('transcript-remove-sheet');
  return trigger;
}

describe('pinned remove-subtitles sheet is a modal dialog', () => {
  beforeEach(() => {
    setViewport(420, 840);
  });

  it('is a labelled modal dialog and moves focus to Cancel on open', async () => {
    await openPinnedSheet();
    const dialog = screen.getByRole('dialog');
    expect(dialog).toHaveAttribute('aria-modal', 'true');
    const labelId = dialog.getAttribute('aria-labelledby');
    expect(labelId).not.toBeNull();
    expect(document.getElementById(labelId ?? '')).toHaveTextContent(
      VIDEO_WORDING.removeSubtitlesTitle,
    );
    expect(screen.getByTestId('transcript-remove-cancel')).toHaveFocus();
  });

  it('makes the player header and the page behind the scrim inert', async () => {
    await openPinnedSheet();
    expect(screen.getByTestId('video-player').closest('[inert]')).not.toBeNull();
    expect(screen.getByTestId('video-scroll')).toHaveAttribute('inert');
    expect(screen.getByTestId('transcript-remove-sheet').closest('[inert]')).toBeNull();
  });

  it('cancels on Escape and returns focus to the Remove subtitles trigger', async () => {
    await openPinnedSheet();
    fireEvent.keyDown(screen.getByTestId('transcript-remove-cancel'), { key: 'Escape' });
    await waitFor(() => {
      expect(screen.queryByTestId('transcript-remove-sheet')).not.toBeInTheDocument();
    });
    expect(screen.getByTestId('video-scroll')).not.toHaveAttribute('inert');
    expect(screen.getByTestId('transcript-remove')).toHaveFocus();
  });

  it('returns focus to the trigger after Cancel and after the scrim', async () => {
    await openPinnedSheet();
    fireEvent.click(screen.getByTestId('transcript-remove-cancel'));
    await waitFor(() => {
      expect(screen.getByTestId('transcript-remove')).toHaveFocus();
    });
    const trigger = screen.getByTestId('transcript-remove');
    fireEvent.click(trigger);
    await screen.findByTestId('transcript-remove-sheet');
    fireEvent.click(screen.getByTestId('transcript-remove-scrim'));
    await waitFor(() => {
      expect(screen.getByTestId('transcript-remove')).toHaveFocus();
    });
  });

  it('does not restore focus to a trigger that is gone after Remove', async () => {
    await openPinnedSheet();
    fireEvent.click(screen.getByRole('button', { name: VIDEO_WORDING.remove }));
    await waitFor(() => {
      expect(screen.queryByTestId('transcript-remove')).not.toBeInTheDocument();
    });
    expect(screen.queryByTestId('transcript-remove-sheet')).not.toBeInTheDocument();
  });

  it('covers the full screen with the overlay while padding the sheet below the pinned stage', async () => {
    const { services } = createFakeServices();
    const store = new TranscriptStore(createPrefixedKeyValueStore(services.keyValueStore));
    await store.save('LtCorVH5ukU', 'WEBVTT\n\n00:00.000 --> 00:05.000\nHola ventana.\n');
    render(
      <VideoScreen
        services={services}
        videoId="LtCorVH5ukU"
        player={() => new FakeVideoPlayerPort()}
        personalUseTranscripts
      />,
    );

    const stage = screen.getByTestId('video-player').parentElement;
    expect(stage).not.toBeNull();
    if (stage !== null) {
      stage.getBoundingClientRect = () => ({
        top: 0,
        left: 0,
        right: 420,
        bottom: 292,
        width: 420,
        height: 292,
        x: 0,
        y: 0,
        toJSON: () => ({}),
      });
    }

    const trigger = await screen.findByTestId('transcript-remove');
    fireEvent.click(trigger);
    await screen.findByTestId('transcript-remove-sheet');

    const overlay = screen.getByTestId('transcript-remove-overlay');
    expect(overlay.style.insetBlockStart).toBe('');
    expect(overlay.style.paddingBlockStart).toBe('292px');
  });
});
