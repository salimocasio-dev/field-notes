import {
  VIDEO_PLAYLIST_PLACES_KEY,
  VIDEO_SAVED_KEY,
  VIDEO_WATCH_PROGRESS_KEY,
  videoTranscriptKey,
} from '@coqui/contracts';
import { FakeKeyValueStore } from '@coqui/testing';
import { describe, expect, it, vi } from 'vitest';
import {
  EMPTY_VIDEO_SHELF_DATA,
  PlayTimeCounter,
  PlaylistPlaceStore,
  TranscriptStore,
  VideoShelf,
  VideoWatchProgressStore,
  createPrefixedKeyValueStore,
  createVideoShelfSource,
  resolveVideoStorage,
} from '../src/index.ts';
import { createFakeServices } from './helpers/fakes.ts';

describe('video storage, stores, play time, and shelf source', () => {
  it('aligns prefixed storage keys with @coqui/contracts and resolves optional storageSpace', async () => {
    const raw = new FakeKeyValueStore();
    const prefixed = createPrefixedKeyValueStore(raw);
    const shelf = new VideoShelf(prefixed);
    await shelf.save('video', 'LtCorVH5ukU', 100);
    expect(raw.read(VIDEO_SAVED_KEY)).not.toBeNull();

    const places = new PlaylistPlaceStore(prefixed);
    await places.save('PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U', 'LtCorVH5ukU');
    expect(raw.read(VIDEO_PLAYLIST_PLACES_KEY)).not.toBeNull();

    const watch = new VideoWatchProgressStore(prefixed);
    await watch.record('LtCorVH5ukU', { watchedSeconds: 90, durationSeconds: 100 });
    expect(raw.read(VIDEO_WATCH_PROGRESS_KEY)).not.toBeNull();
    expect(watch.read('LtCorVH5ukU')?.completed).toBe(true);
    expect(watch.isWatched('LtCorVH5ukU')).toBe(true);

    const transcripts = new TranscriptStore(prefixed);
    await transcripts.save('LtCorVH5ukU', 'WEBVTT\n\n00:01.000 --> 00:02.000\nHola\n');
    expect(raw.read(videoTranscriptKey('LtCorVH5ukU'))).toContain('Hola');
    await transcripts.remove('LtCorVH5ukU');
    expect(transcripts.read('LtCorVH5ukU')).toBeNull();

    // Uses storageSpace('video') when wired
    const { services } = createFakeServices();
    const customVideoStore = new FakeKeyValueStore();
    const withSpace = Object.assign({}, services, {
      storageSpace: (space: string) => (space === 'video' ? customVideoStore : raw),
    });
    expect(resolveVideoStorage(withSpace)).toBe(customVideoStore);
  });

  it('tracks PlayTimeCounter accurately across play/pause/takeMinutes', () => {
    let now = 1000;
    const counter = new PlayTimeCounter(() => now);
    expect(counter.running).toBe(false);
    counter.setPlaying(true);
    expect(counter.running).toBe(true);
    now += 30_000;
    expect(counter.playedMs).toBe(30_000);
    expect(counter.takeMinutes()).toBe(0.5);
    now += 60_000;
    counter.setPlaying(false);
    expect(counter.running).toBe(false);
    expect(counter.takeMinutes()).toBe(1);
    expect(counter.playedMs).toBe(90_000);
  });

  it('creates non-throwing VideoShelfSource with saved and suggested modes and live changes', async () => {
    const videoStore = new FakeKeyValueStore();
    const { progressStore } = createFakeServices();
    const source = createVideoShelfSource({
      videoStore,
      progress: progressStore,
      languageCode: () => 'es',
    });

    const onChange = vi.fn();
    const unsub = source.changes.subscribe(onChange);

    // Initially suggested playlists
    const initial = source.shelf;
    expect(initial.hasSaved).toBe(false);
    expect(initial.cards.length).toBeGreaterThan(0);

    // Save a video -> switches to saved shelf and fires changes
    const shelf = new VideoShelf(videoStore);
    await shelf.save('video', 'LtCorVH5ukU', 500);
    expect(onChange).toHaveBeenCalledTimes(1);
    const afterSave = source.shelf;
    expect(afterSave.hasSaved).toBe(true);
    expect(afterSave.cards[0]).toMatchObject({
      id: 'LtCorVH5ukU',
      kind: 'video',
      title: 'Learn Spanish Video Series Buena Gente S1 E1',
    });
    unsub();

    // Non-throwing on broken store
    const brokenStore = {
      read: () => {
        throw new Error('disk failure');
      },
      write: () => Promise.resolve(),
    };
    const brokenSource = createVideoShelfSource({ videoStore: brokenStore });
    expect(brokenSource.shelf).toEqual(EMPTY_VIDEO_SHELF_DATA);
  });
});
