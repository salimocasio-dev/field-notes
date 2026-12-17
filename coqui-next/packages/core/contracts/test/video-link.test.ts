// Port of video_link_test.dart (the link cases; VideoRoute is not part of this port).
import { describe, expect, test } from 'vitest';
import {
  isYouTubePlaylistId,
  isYouTubeVideoId,
  youTubePlaylistId,
  youTubeVideoId,
} from '../src/index';

const id = 'dQw4w9WgXcQ';
const list = 'PLtest_playlist_0001';

describe('youTubeVideoId', () => {
  test.each([
    `https://www.youtube.com/watch?v=${id}`,
    `https://youtube.com/watch?v=${id}&t=30s`,
    `http://m.youtube.com/watch?feature=share&v=${id}`,
    `youtube.com/watch?v=${id}`,
    `  https://youtu.be/${id}?si=abc  `,
    `youtu.be/${id}`,
    `https://www.youtu.be/${id}`,
    `https://www.youtube.com/shorts/${id}`,
    `https://www.youtube.com/embed/${id}`,
    `https://www.youtube.com/live/${id}?si=x`,
    `https://music.youtube.com/watch?v=${id}`,
    `HTTPS://WWW.YouTube.COM/watch?v=${id}`,
    `https://www.youtube.com/watch?v=${id}#t=3`,
    `https://www.youtube.com:443/watch?v=${id}`,
    `https://user@www.youtube.com/watch?v=${id}`,
    `https://www.youtube.com//watch//?v=${id}`,
    `https://www.youtube.com/%73horts/${id}`,
  ])('reads the id from %s', (link) => {
    expect(youTubeVideoId(link)).toBe(id);
  });

  test.each([
    '',
    '   ',
    'hola',
    id,
    'https://vimeo.com/123456',
    'https://www.youtube.com/',
    'https://www.youtube.com/watch',
    'https://www.youtube.com/watch?v=short',
    'https://www.youtube.com/@DreamingSpanish',
    'https://www.youtube.com/playlist?list=PL123',
    'https://youtu.be/',
    'https://youtu.be/a/b',
    `https://notyoutube.com/watch?v=${id}`,
    `https://www.youtube.com.evil.com/watch?v=${id}`,
    `ftp://youtube.com/watch?v=${id}`,
    'https://youtu.be/%FF',
    'youtube.com/watch?v=%FF',
    'https://www.youtube.com/shorts/%E0%A4%A',
    'https://[::1',
    `https://www.youtube.com:abc/watch?v=${id}`,
    `https://www.youtube.com/channel/${id}`,
    `https://www.youtube.com/shorts/${id}/extra`,
    `https://www.youtube.com/watch/${id}`,
    'foo/bar://youtube.com',
  ])('gives null for %s', (link) => {
    expect(youTubeVideoId(link)).toBeNull();
  });

  test('the last v parameter wins, as Dart queryParameters does', () => {
    expect(youTubeVideoId(`https://www.youtube.com/watch?v=aaaaaaaaaaa&v=${id}`)).toBe(id);
    expect(youTubeVideoId(`https://www.youtube.com/watch?v=${id}&v=short`)).toBeNull();
  });

  test('a percent-encoded or plus-encoded query value is decoded', () => {
    expect(youTubeVideoId(`https://www.youtube.com/watch?v=%64Qw4w9WgXcQ`)).toBe(id);
    expect(youTubeVideoId(`https://www.youtube.com/watch?x=%FF&v=${id}`)).toBeNull();
  });
});

describe('hosts and separators', () => {
  const trick = `https://other.example\\@youtube.com/watch?v=${id}&list=${list}`;

  test('a backslash ends the host, so a youtube.com after it is not the host', () => {
    expect(youTubeVideoId(trick)).toBeNull();
    expect(youTubePlaylistId(trick)).toBeNull();
  });

  test('a backslash after the host is a path separator', () => {
    expect(youTubeVideoId(`https://www.youtube.com\\watch?v=${id}`)).toBe(id);
    expect(youTubeVideoId(`https://www.youtube.com\\shorts\\${id}`)).toBe(id);
    expect(youTubePlaylistId(`https://www.youtube.com\\playlist?list=${list}`)).toBe(list);
  });

  test('dot segments are removed from the path', () => {
    expect(youTubeVideoId(`https://youtube.com/a/../watch?v=${id}`)).toBe(id);
    expect(youTubeVideoId(`https://youtube.com/./watch?v=${id}`)).toBe(id);
    expect(youTubeVideoId(`https://youtube.com/watch/../../watch?v=${id}`)).toBe(id);
    expect(youTubeVideoId(`https://youtube.com/watch/..?v=${id}`)).toBeNull();
    expect(youTubePlaylistId(`https://youtube.com/x/../playlist?list=${list}`)).toBe(list);
  });
});

describe('isYouTubeVideoId', () => {
  test('is 11 letters, digits, - or _', () => {
    expect(isYouTubeVideoId(id)).toBe(true);
    expect(isYouTubeVideoId('a-b_c-d_e-f')).toBe(true);
    expect(isYouTubeVideoId('dQw4w9WgXc')).toBe(false);
    expect(isYouTubeVideoId('dQw4w9WgXcQ1')).toBe(false);
    expect(isYouTubeVideoId('dQw4w9WgX/Q')).toBe(false);
    expect(isYouTubeVideoId('dQw4w9WgXc\n')).toBe(false);
  });
});

describe('isYouTubePlaylistId', () => {
  test.each([
    'PLtest_playlist_0001',
    'UUtest-uploads-0001',
    'RDtestmixid00',
    'a'.repeat(13),
    'a'.repeat(64),
  ])('accepts %s', (value) => {
    expect(isYouTubePlaylistId(value)).toBe(true);
  });

  test.each([
    '',
    'PLshort',
    'a'.repeat(12),
    'a'.repeat(65),
    'PLtest playlist01',
    'PLtest.playlist01',
    'PLtest/playlist01',
  ])('rejects %s', (value) => {
    expect(isYouTubePlaylistId(value)).toBe(false);
  });
});

describe('youTubePlaylistId', () => {
  test.each([
    `https://www.youtube.com/playlist?list=${list}`,
    `https://youtube.com/playlist?list=${list}&si=x`,
    `https://www.youtube.com/watch?v=${id}&list=${list}`,
    `https://www.youtube.com/watch?list=${list}&v=${id}&index=2`,
    `https://youtu.be/${id}?list=${list}`,
    `https://m.youtube.com/playlist?list=${list}`,
    `https://music.youtube.com/playlist?list=${list}`,
    `http://www.youtube.com/playlist?list=${list}`,
    `youtube.com/playlist?list=${list}`,
    `  youtu.be/${id}?list=${list}&t=3  `,
  ])('reads list= from %s', (link) => {
    expect(youTubePlaylistId(link)).toBe(list);
  });

  test.each([
    '',
    '   ',
    'hola',
    '%%%:::',
    'https://[bad',
    `https://vimeo.com/playlist?list=${list}`,
    `https://example.com/watch?v=${id}&list=${list}`,
    `https://www.youtube.com/watch?v=${id}`,
    'https://www.youtube.com/playlist',
    'https://www.youtube.com/playlist?list=',
    'https://www.youtube.com/playlist?list=short',
    'https://www.youtube.com/playlist?list=PLbad%20chars%20here',
    `https://www.youtube.com/channel/x?list=${list}`,
    `ftp://www.youtube.com/playlist?list=${list}`,
    `https://youtu.be/a/b?list=${list}`,
  ])('gives null for %s', (link) => {
    expect(youTubePlaylistId(link)).toBeNull();
  });
});
