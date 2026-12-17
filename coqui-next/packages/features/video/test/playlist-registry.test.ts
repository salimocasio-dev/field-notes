import { describe, expect, it } from 'vitest';
import {
  BUNDLED_TRANSCRIPT_PATHS,
  PLAYLISTS,
  allowBundledTranscriptFor,
  bundledTranscriptAssetFor,
  enabledPlaylists,
  loadBundledTranscript,
  parseSubtitles,
  playlistById,
  playlistFor,
  transcriptAssetForVideo,
  videoFor,
} from '../src/index.ts';

describe('playlist-registry & bundled VTT assets', () => {
  it('ships all 7 playlists and loads and parses all 12 bundled .vtt transcripts', async () => {
    expect(PLAYLISTS).toHaveLength(7);
    expect(BUNDLED_TRANSCRIPT_PATHS).toHaveLength(12);

    for (const assetPath of BUNDLED_TRANSCRIPT_PATHS) {
      const raw = await loadBundledTranscript(assetPath);
      expect(raw, `missing ${assetPath}`).not.toBeNull();
      const cues = parseSubtitles(raw ?? '');
      expect(cues.length, `empty cues for ${assetPath}`).toBeGreaterThan(0);

      const relativePath = assetPath.replace('packages/feature_video/', '');
      const relRaw = await loadBundledTranscript(relativePath);
      expect(relRaw).toBe(raw);
    }

    expect(await loadBundledTranscript('assets/transcripts/does-not-exist.vtt')).toBeNull();
  });

  it('supports legacy videoele-a1 lookup, playlistFor list= id lookup, and personalUseTranscripts gating', () => {
    expect(playlistById('videoele-a1')?.id).toBe('videoele-spanish-a1');
    const buenaGente = playlistFor('PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U');
    expect(buenaGente?.id).toBe('spanish-playground-buena-gente');
    expect(buenaGente?.items).toHaveLength(9);

    const kerry = playlistFor('PLROaD0qlVIRJh40X3uf5SFROMGWXJGmlO');
    expect(kerry?.id).toBe('spanish-with-kerry-boricua');
    expect(kerry?.items).toHaveLength(61);

    expect(videoFor('LtCorVH5ukU')?.title).toContain('Buena Gente');
    expect(enabledPlaylists({ enablePending: false })).toHaveLength(0);

    if (buenaGente !== null && buenaGente.items[0] !== undefined) {
      expect(allowBundledTranscriptFor(buenaGente, false)).toBe(false);
      expect(allowBundledTranscriptFor(buenaGente, true)).toBe(true);
      expect(bundledTranscriptAssetFor(buenaGente, buenaGente.items[0], false)).toBeNull();
      expect(bundledTranscriptAssetFor(buenaGente, buenaGente.items[0], true)).toBe(
        'packages/feature_video/assets/transcripts/LtCorVH5ukU.vtt',
      );
    }

    expect(transcriptAssetForVideo('LtCorVH5ukU', { personalUseTranscripts: false })).toBeNull();
    expect(transcriptAssetForVideo('LtCorVH5ukU', { personalUseTranscripts: true })).toBe(
      'packages/feature_video/assets/transcripts/LtCorVH5ukU.vtt',
    );
  });
});
