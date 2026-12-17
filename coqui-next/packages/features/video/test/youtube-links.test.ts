import { describe, expect, it } from 'vitest';
import {
  isYouTubePlaylistId,
  isYouTubeVideoId,
  openExternalUrlWithFallback,
  youTubePlaylistId,
  youTubePlaylistUrl,
  youTubeThumbnailUrl,
  youTubeVideoId,
  youTubeVideoUrl,
} from '../src/index.ts';

describe('youtube-links', () => {
  it('validates YouTube video and playlist ids', () => {
    expect(isYouTubeVideoId('LtCorVH5ukU')).toBe(true);
    expect(isYouTubeVideoId('vM-DcZbd2Vc')).toBe(true);
    expect(isYouTubeVideoId('short')).toBe(false);
    expect(isYouTubeVideoId('too_long_12345')).toBe(false);
    expect(isYouTubeVideoId('invalid!id1')).toBe(false);

    expect(isYouTubePlaylistId('PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U')).toBe(true);
    expect(isYouTubePlaylistId('UU1234567890123')).toBe(true);
    expect(isYouTubePlaylistId('too-short')).toBe(false);
  });

  it('extracts video ids from all supported YouTube URL forms', () => {
    expect(youTubeVideoId('https://www.youtube.com/watch?v=LtCorVH5ukU&t=30s')).toBe(
      'LtCorVH5ukU',
    );
    expect(youTubeVideoId('youtube.com/watch?v=LtCorVH5ukU')).toBe('LtCorVH5ukU');
    expect(youTubeVideoId('https://m.youtube.com/watch?v=LtCorVH5ukU')).toBe('LtCorVH5ukU');
    expect(youTubeVideoId('https://music.youtube.com/watch?v=LtCorVH5ukU')).toBe('LtCorVH5ukU');
    expect(youTubeVideoId('https://youtu.be/LtCorVH5ukU?si=abc')).toBe('LtCorVH5ukU');
    expect(youTubeVideoId('https://www.youtube.com/shorts/LtCorVH5ukU')).toBe('LtCorVH5ukU');
    expect(youTubeVideoId('https://www.youtube.com/embed/LtCorVH5ukU')).toBe('LtCorVH5ukU');
    expect(youTubeVideoId('https://www.youtube.com/live/LtCorVH5ukU')).toBe('LtCorVH5ukU');

    expect(youTubeVideoId('')).toBeNull();
    expect(youTubeVideoId('https://vimeo.com/12345')).toBeNull();
    expect(youTubeVideoId('https://www.youtube.com/playlist?list=PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U')).toBeNull();
    expect(youTubeVideoId('not a url :::')).toBeNull();
  });

  it('extracts playlist ids from watch, playlist, and youtu.be links', () => {
    const listId = 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U';
    expect(youTubePlaylistId(`https://www.youtube.com/playlist?list=${listId}`)).toBe(listId);
    expect(youTubePlaylistId(`https://www.youtube.com/watch?v=LtCorVH5ukU&list=${listId}`)).toBe(
      listId,
    );
    expect(youTubePlaylistId(`https://youtu.be/LtCorVH5ukU?list=${listId}`)).toBe(listId);
    expect(youTubePlaylistId('https://www.youtube.com/watch?v=LtCorVH5ukU')).toBeNull();
    expect(youTubePlaylistId('https://example.com/playlist?list=PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U')).toBeNull();
  });
});

describe('youtube-urls', () => {
  it('builds thumbnail, video, and playlist URLs', () => {
    expect(youTubeThumbnailUrl('LtCorVH5ukU')).toBe(
      'https://i.ytimg.com/vi/LtCorVH5ukU/mqdefault.jpg',
    );
    expect(youTubeVideoUrl('LtCorVH5ukU')).toBe('https://www.youtube.com/watch?v=LtCorVH5ukU');
    expect(youTubeVideoUrl('LtCorVH5ukU', 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U')).toBe(
      'https://www.youtube.com/watch?v=LtCorVH5ukU&list=PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
    );
    expect(youTubePlaylistUrl({ playlistId: 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U' })).toBe(
      'https://www.youtube.com/playlist?list=PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
    );
    expect(youTubePlaylistUrl({ playlistId: 'custom-slug', title: 'Buena Gente' })).toBe(
      'https://www.youtube.com/results?search_query=Buena+Gente',
    );
    expect(youTubePlaylistUrl()).toBe('https://www.youtube.com/');
  });

  it('uses fallback clipboard when external opener is absent, fails, or throws', async () => {
    expect(
      await openExternalUrlWithFallback('https://www.youtube.com/watch?v=LtCorVH5ukU', {
        opener: () => Promise.resolve(true),
        fallback: () => Promise.resolve(true),
      }),
    ).toBe(false);

    expect(
      await openExternalUrlWithFallback('https://www.youtube.com/watch?v=LtCorVH5ukU', {
        opener: () => Promise.reject(new Error('failed')),
        fallback: () => Promise.resolve(true),
      }),
    ).toBe(true);

    expect(
      await openExternalUrlWithFallback('https://www.youtube.com/watch?v=LtCorVH5ukU', {
        opener: () => Promise.resolve(false),
        fallback: () => Promise.reject(new Error('clipboard unavailable')),
      }),
    ).toBe(false);
  });
});
