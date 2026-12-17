// video_shelf.dart: the shelf data, its frozen empty value and the source seam.
import { describe, expect, expectTypeOf, test } from 'vitest';
import {
  EMPTY_VIDEO_SHELF_DATA,
  VIDEO_SHELF_KINDS,
  type Subscribable,
  type VideoShelfCard,
  type VideoShelfData,
  type VideoShelfKind,
  type VideoShelfSource,
} from '../src/index';

describe('video shelf', () => {
  test('the kinds are the Dart enum names in order', () => {
    expect(VIDEO_SHELF_KINDS).toEqual(['video', 'playlist']);
    expectTypeOf<VideoShelfKind>().toEqualTypeOf<'video' | 'playlist'>();
  });

  test('the empty shelf has no cards, none saved, and is deeply frozen', () => {
    expect(EMPTY_VIDEO_SHELF_DATA).toEqual({ cards: [], hasSaved: false });
    expect(Object.isFrozen(EMPTY_VIDEO_SHELF_DATA)).toBe(true);
    expect(Object.isFrozen(EMPTY_VIDEO_SHELF_DATA.cards)).toBe(true);
    expect(() => {
      (EMPTY_VIDEO_SHELF_DATA.cards as VideoShelfCard[]).push({
        id: 'x',
        kind: 'video',
        title: '',
        thumbnailVideoId: null,
        openVideoId: null,
        playlistId: null,
        suggested: false,
      });
    }).toThrow(TypeError);
  });

  test('a card needs only the required fields; the numbers and labels are optional and nullable', () => {
    const lone: VideoShelfCard = {
      id: 'dQw4w9WgXcQ',
      kind: 'video',
      title: '',
      thumbnailVideoId: 'dQw4w9WgXcQ',
      openVideoId: 'dQw4w9WgXcQ',
      playlistId: null,
      suggested: false,
    };
    const full: VideoShelfCard = {
      ...lone,
      kind: 'playlist',
      durationSeconds: 90,
      watchedSeconds: null,
      totalMinutes: 20,
      watchedMinutes: 5,
      videoCount: 4,
      watchedCount: 1,
      cefrLevel: 'A1',
      accent: 'Mexico',
      suggested: true,
    };
    const data: VideoShelfData = { cards: [lone, full], hasSaved: true };
    expect(data.cards).toHaveLength(2);
  });

  test('a source gives the shelf and a Subscribable of changes', () => {
    expectTypeOf<VideoShelfSource>().toEqualTypeOf<{
      readonly shelf: VideoShelfData;
      readonly changes: Subscribable<void>;
    }>();
    const listeners = new Set<() => void>();
    const source: VideoShelfSource = {
      shelf: EMPTY_VIDEO_SHELF_DATA,
      changes: {
        subscribe: (listener) => {
          listeners.add(listener);
          return () => listeners.delete(listener);
        },
      },
    };
    let fired = 0;
    const stop = source.changes.subscribe(() => (fired += 1));
    for (const listener of listeners) listener();
    stop();
    for (const listener of listeners) listener();
    expect(fired).toBe(1);
  });
});
