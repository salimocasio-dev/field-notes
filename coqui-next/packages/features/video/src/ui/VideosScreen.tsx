import { normalizeForLanguage, type KeyValueStore } from '@coqui/contracts';
import { NocheScreen, a11yLabel, typeClass, useNextAction } from '@coqui/ui';
import type { CoquiServices } from '@coqui/wiring';
import { useEffect, useMemo, useState } from 'react';
import { knownWordsFrom, learnerCefrLevel, seenWordsFrom } from '../learner.ts';
import { PlaylistPlaceStore } from '../playlist-place.ts';
import {
  ENABLE_PENDING_PERMISSION_PLAYLISTS,
  PLAYLISTS,
  bundledTranscriptAssetFor,
  enabledPlaylists,
  playlistFor,
  videoFor,
  type Playlist,
} from '../playlists/playlist-registry.ts';
import { TranscriptScorer, type ComprehensionScore } from '../transcript-scorer.ts';
import { PERSONAL_USE_TRANSCRIPTS } from '../transcripts/auto-transcript.ts';
import { TranscriptStore } from '../transcripts/transcript-store.ts';
import { rankFeed } from '../video-feed.ts';
import { VideoShelf, type SavedItem } from '../video-shelf.ts';
import { resolveVideoStorage } from '../video-storage.ts';
import { videoStoreChanges } from '../video-store-changes.ts';
import { VIDEO_WORDING } from '../wording.ts';
import { youTubePlaylistId, youTubeVideoId } from '../youtube-links.ts';
import { VideoBackButton } from './VideoBackButton.tsx';
import { VideoField } from './VideoField.tsx';
import { VideoLegalFooter } from './VideoQueueSection.tsx';
import { YouTubeThumbnail } from './YouTubeThumbnail.tsx';
import './video-styles.css';

export type TranscriptLoader = (assetPath: string) => Promise<string | null>;

export interface VideosScreenProps {
  readonly services: CoquiServices;
  readonly videoStore?: KeyValueStore | undefined;
  readonly loadTranscript?: TranscriptLoader | undefined;
  readonly playlists?: readonly Playlist[] | undefined;
  readonly enablePending?: boolean | undefined;
  readonly personalUseTranscripts?: boolean | undefined;
}

export function VideosScreen({
  services,
  videoStore: explicitVideoStore,
  loadTranscript,
  playlists = PLAYLISTS,
  enablePending = ENABLE_PENDING_PERMISSION_PLAYLISTS,
  personalUseTranscripts = PERSONAL_USE_TRANSCRIPTS,
}: VideosScreenProps) {
  const storage = useMemo(
    () => resolveVideoStorage(services, explicitVideoStore),
    [services, explicitVideoStore],
  );
  const shelf = useMemo(() => new VideoShelf(storage), [storage]);
  const transcripts = useMemo(() => new TranscriptStore(storage), [storage]);
  const places = useMemo(() => new PlaylistPlaceStore(storage), [storage]);

  const [linkText, setLinkText] = useState('');
  const [saved, setSaved] = useState<readonly SavedItem[]>(() => shelf.read());
  const [validationLine, setValidationLine] = useState<string | null>(null);
  const [percents, setPercents] = useState<Readonly<Record<string, number>>>({});

  const enabled = useMemo(
    () => enabledPlaylists({ all: playlists, enablePending }),
    [playlists, enablePending],
  );

  useEffect(() => {
    setSaved(shelf.read());
    return videoStoreChanges(storage).subscribe(() => {
      setSaved(shelf.read());
    });
  }, [storage, shelf]);

  useEffect(() => {
    let cancelled = false;
    const normalize = (value: string | null): string =>
      normalizeForLanguage(services.language, value);
    const scorer = new TranscriptScorer({
      normalize,
      knownWords: knownWordsFrom(services.progressStore.words, normalize),
      seenWords: seenWordsFrom(services.progressStore.words, normalize),
    });

    const loadPlaylistTexts = async (playlist: Playlist): Promise<(string | null)[]> => {
      const results = new Array<string | null>(playlist.items.length).fill(null);
      const pending: { readonly index: number; readonly asset: string }[] = [];
      for (let i = 0; i < playlist.items.length; i++) {
        const video = playlist.items[i];
        if (video === undefined) continue;
        const cached = transcripts.read(video.videoId);
        if (cached !== null) {
          results[i] = cached;
        } else {
          const asset = bundledTranscriptAssetFor(playlist, video, personalUseTranscripts);
          if (asset !== null && loadTranscript !== undefined) {
            pending.push({ index: i, asset });
          }
        }
      }
      if (loadTranscript === undefined || pending.length === 0) return results;
      const batchSize = 8;
      for (let start = 0; start < pending.length; start += batchSize) {
        if (cancelled) return results;
        const batch = pending.slice(start, start + batchSize);
        const loaded = await Promise.all(
          batch.map(async (item) => {
            try {
              return await loadTranscript(item.asset);
            } catch {
              return null;
            }
          }),
        );
        for (let j = 0; j < batch.length; j++) {
          const entry = batch[j];
          if (entry !== undefined) results[entry.index] = loaded[j] ?? null;
        }
      }
      return results;
    };

    const scoreAll = async (): Promise<void> => {
      const found: Record<string, number> = {};
      for (const playlist of enabled) {
        const texts = await loadPlaylistTexts(playlist);
        if (cancelled) return;
        let best: ComprehensionScore | null = null;
        for (const text of texts) {
          if (text === null || text.trim() === '') continue;
          const score = scorer.scoreSubtitles(text);
          if (best === null || score.distanceFromSweetSpot < best.distanceFromSweetSpot) {
            best = score;
          }
        }
        if (best !== null) found[playlist.id] = best.knownPercent;
      }
      if (!cancelled) {
        setPercents((prev) => ({ ...prev, ...found }));
      }
    };

    void scoreAll();
    return () => {
      cancelled = true;
    };
  }, [enabled, loadTranscript, personalUseTranscripts, services.language, services.progressStore, transcripts]);

  const openVideo = (videoId: string, playlistId: string | null = null): void => {
    services.appNavigator.go({ type: 'videoRoute', videoId, playlistId });
  };

  const openPlaylist = (playlistId: string): void => {
    setValidationLine(null);
    services.appNavigator.go({ type: 'playlistRoute', playlistId });
  };

  const handleOpen = (): void => {
    const videoId = youTubeVideoId(linkText);
    const listId = youTubePlaylistId(linkText);
    if (videoId !== null) {
      openVideo(videoId, listId);
      return;
    }
    if (listId !== null) {
      const playlist = playlistFor(listId, { all: playlists, enablePending });
      setLinkText('');
      openPlaylist(playlist?.youTubePlaylistId ?? playlist?.id ?? listId);
      return;
    }
    setValidationLine(VIDEO_WORDING.badLink);
  };

  const handleRemoveSaved = async (item: SavedItem): Promise<void> => {
    const next = await shelf.remove(item.kind, item.id);
    setSaved(next);
  };

  const savedPlaylistIds = useMemo(() => {
    const ids = new Set<string>();
    for (const item of saved) {
      if (item.kind !== 'playlist') continue;
      ids.add(item.id);
      const resolved = playlistFor(item.id, { all: playlists, enablePending });
      if (resolved !== null) {
        ids.add(resolved.id);
        if (resolved.youTubePlaylistId !== null && resolved.youTubePlaylistId !== undefined) {
          ids.add(resolved.youTubePlaylistId);
        }
      }
    }
    return ids;
  }, [saved, playlists, enablePending]);

  const suggested = useMemo(
    () =>
      enabled.filter(
        (playlist) =>
          !savedPlaylistIds.has(playlist.id) &&
          (playlist.youTubePlaylistId === null ||
            playlist.youTubePlaylistId === undefined ||
            !savedPlaylistIds.has(playlist.youTubePlaylistId)),
      ),
    [enabled, savedPlaylistIds],
  );

  const ranked = rankFeed(
    suggested.map((playlist) => ({
      playlist,
      knownPercent: percents[playlist.id] ?? null,
    })),
    learnerCefrLevel(services.progressStore.levelResult),
  );

  const linkHasText = linkText.trim() !== '';

  return (
    <NocheScreen>
      <div data-testid="videos-list" className="coqui-video-page">
        <header className="coqui-video-header">
          <div className="coqui-video-header-start">
            <VideoBackButton
              wrapTestId="videos-back-wrap"
              label={a11yLabel('back', { courseWords: services.language.a11yWords })}
              onPress={() => {
                services.appNavigator.back();
              }}
            />
            <h1 className={`${typeClass('pageTitle')} coqui-video-text`}>
              {VIDEO_WORDING.hubTitle}
            </h1>
          </div>
        </header>

        <section className="coqui-video-paste">
          <VideoField
            type="url"
            dir="ltr"
            testId="videos-link"
            label={VIDEO_WORDING.pasteLabel}
            placeholder={VIDEO_WORDING.pasteHint}
            value={linkText}
            onChange={(value) => {
              setLinkText(value);
              if (validationLine !== null) setValidationLine(null);
            }}
            onEnter={linkHasText ? handleOpen : undefined}
          />

          <div data-testid="videos-open-wrap" className="coqui-video-open-wrap">
            <OpenPill label={VIDEO_WORDING.open} onPress={linkHasText ? handleOpen : undefined} />
          </div>

          {validationLine !== null && (
            <div
              role="status"
              aria-live="polite"
              data-testid="videos-line"
              className={`coqui-video-paste-line ${typeClass('bodySmall')} coqui-video-label`}
            >
              {validationLine}
            </div>
          )}

          <p
            data-testid="videos-hint"
            className={`coqui-video-paste-hint ${typeClass('bodySmall')} coqui-video-label`}
          >
            {VIDEO_WORDING.hubHint}
          </p>
        </section>

        {saved.length > 0 && (
          <section>
            <h2
              data-testid="videos-saved-section"
              className={`coqui-video-section-title ${typeClass('row')} coqui-video-text`}
            >
              {VIDEO_WORDING.savedShelf}
            </h2>
            {saved.map((item) => {
              const isVideo = item.kind === 'video';
              const knownVideo = isVideo
                ? videoFor(item.id, { all: playlists, enablePending })
                : null;
              const playlist = isVideo
                ? null
                : playlistFor(item.id, { all: playlists, enablePending });
              const rawTitle = (isVideo ? knownVideo?.title : playlist?.title)?.trim() ?? '';
              const label =
                rawTitle !== ''
                  ? rawTitle
                  : `${isVideo ? VIDEO_WORDING.savedVideo : VIDEO_WORDING.savedPlaylist} · ${item.id}`;
              const placeIndex =
                playlist !== null && playlist.items.length > 0 ? places.indexFor(playlist) : -1;
              const placeText =
                placeIndex >= 0 && playlist !== null
                  ? VIDEO_WORDING.position(placeIndex, playlist.items.length)
                  : null;
              const thumbId = isVideo
                ? item.id
                : (playlist?.items[0]?.videoId ?? null);

              return (
                <div key={`${item.kind}-${item.id}`} className="coqui-video-saved-row">
                  <button
                    type="button"
                    data-testid={`videos-saved-${item.kind}-${item.id}`}
                    aria-label={placeText !== null ? `${label}, ${placeText}` : label}
                    className="noche-pressable coqui-video-saved-open"
                    onClick={() => {
                      if (isVideo) openVideo(item.id);
                      else openPlaylist(playlist?.youTubePlaylistId ?? playlist?.id ?? item.id);
                    }}
                  >
                    <YouTubeThumbnail
                      videoId={thumbId}
                      width={80}
                      height={45}
                      borderRadius={8}
                      testId={`videos-saved-thumb-${item.id}`}
                    />
                    <span className="coqui-video-saved-text">
                      <span className={`${typeClass('body')} coqui-video-text coqui-video-ellipsis`}>
                        {label}
                      </span>
                      {placeText !== null && (
                        <span className={`${typeClass('bodySmall')} coqui-video-label`}>
                          {placeText}
                        </span>
                      )}
                    </span>
                  </button>
                  <button
                    type="button"
                    data-testid={`videos-remove-${item.kind}-${item.id}`}
                    aria-label={VIDEO_WORDING.remove}
                    className={`noche-pressable coqui-video-remove ${typeClass('body')} coqui-video-label`}
                    onClick={() => {
                      void handleRemoveSaved(item);
                    }}
                  >
                    {VIDEO_WORDING.remove}
                  </button>
                </div>
              );
            })}
          </section>
        )}

        <section>
          <h2
            data-testid="videos-suggested-section"
            className={`coqui-video-section-title ${typeClass('row')} coqui-video-text`}
          >
            {VIDEO_WORDING.suggested}
          </h2>
          {ranked.length === 0 ? (
            <div className={`coqui-video-plain ${typeClass('bodySmall')} coqui-video-label`}>
              {VIDEO_WORDING.noSuggestions}
            </div>
          ) : (
            ranked.map((entry) => {
              const playlist = entry.playlist;
              const percent = entry.knownPercent ?? null;
              const firstThumb = playlist.items[0]?.videoId ?? null;
              return (
                <div key={playlist.id} className="coqui-video-card-slot">
                  <button
                    type="button"
                    data-testid={`videos-card-${playlist.id}`}
                    aria-label={`${playlist.title}, ${playlist.creator}`}
                    className="noche-pressable coqui-video-suggestion-btn"
                    onClick={() => {
                      openPlaylist(playlist.youTubePlaylistId ?? playlist.id);
                    }}
                  >
                    <YouTubeThumbnail
                      videoId={firstThumb}
                      width={80}
                      height={45}
                      borderRadius={8}
                      testId={`videos-card-thumb-${playlist.id}`}
                    />
                    <span className="coqui-video-suggestion-body">
                      <span className="coqui-video-suggestion-top">
                        <span className={`${typeClass('row')} coqui-video-text`}>
                          {playlist.title}
                        </span>
                        {percent !== null && (
                          <span
                            data-testid={`videos-badge-${playlist.id}`}
                            aria-label={VIDEO_WORDING.percentKnownLabel(percent)}
                            className={`coqui-video-badge ${typeClass('labelStrong')} coqui-video-accent-listening`}
                          >
                            {VIDEO_WORDING.percentKnown(percent)}
                          </span>
                        )}
                      </span>
                      <span
                        className={`coqui-video-suggestion-creator ${typeClass('bodySmall')} coqui-video-label`}
                      >
                        {playlist.creator}
                      </span>
                      <span
                        data-testid={`videos-card-level-accent-${playlist.id}`}
                        className={`${typeClass('bodySmall')} coqui-video-label`}
                      >
                        {VIDEO_WORDING.levelAccent(playlist.cefrLevel, playlist.accent)}
                      </span>
                      <span className={`${typeClass('bodySmall')} coqui-video-label`}>
                        {playlist.attribution}
                      </span>
                    </span>
                  </button>
                </div>
              );
            })
          )}
        </section>

        <VideoLegalFooter testId="videos-legal" />
      </div>
    </NocheScreen>
  );
}

interface OpenPillProps {
  readonly label: string;
  readonly onPress: (() => void) | undefined;
}

/** The Open pill: orange while there is a link to open and this screen grants it, grey without one. */
function OpenPill({ label, onPress }: OpenPillProps) {
  const enabled = onPress !== undefined;
  const granted = useNextAction(enabled, 'VideosScreen Open');
  const look = !enabled ? 'disabled' : granted ? 'next' : 'quiet';
  return (
    <button
      type="button"
      data-look={look}
      disabled={!enabled}
      aria-label={label}
      className={`noche-pressable coqui-video-next-fill coqui-video-open-pill ${typeClass('button')}`}
      onClick={onPress}
    >
      {label}
    </button>
  );
}
