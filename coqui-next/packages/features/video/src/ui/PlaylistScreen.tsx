import type { ExternalUrlOpener, KeyValueStore } from '@coqui/contracts';
import { NocheIcon, NocheScreen, typeClass, useNextAction } from '@coqui/ui';
import type { CoquiServices } from '@coqui/wiring';
import { useEffect, useMemo, useRef, useState } from 'react';
import { PlaylistPlaceStore } from '../playlist-place.ts';
import {
  ENABLE_PENDING_PERMISSION_PLAYLISTS,
  PLAYLISTS,
  bundledTranscriptAssetFor,
  playlistFor,
  type Playlist,
  type VideoItem,
} from '../playlists/playlist-registry.ts';
import { PERSONAL_USE_TRANSCRIPTS } from '../transcripts/auto-transcript.ts';
import { TranscriptStore } from '../transcripts/transcript-store.ts';
import { VideoShelf, type SavedItem } from '../video-shelf.ts';
import { resolveVideoStorage } from '../video-storage.ts';
import { videoStoreChanges } from '../video-store-changes.ts';
import { VIDEO_WORDING } from '../wording.ts';
import { openExternalUrlWithFallback, youTubePlaylistUrl } from '../youtube-urls.ts';
import { VideoBackButton } from './VideoBackButton.tsx';
import { VideoLegalFooter } from './VideoQueueSection.tsx';
import { YouTubeThumbnail } from './YouTubeThumbnail.tsx';
import './video-styles.css';

export interface PlaylistScreenProps {
  readonly services: CoquiServices;
  readonly playlistId: string;
  readonly videoStore?: KeyValueStore | undefined;
  readonly playlists?: readonly Playlist[] | undefined;
  readonly enablePending?: boolean | undefined;
  readonly personalUseTranscripts?: boolean | undefined;
  readonly openExternalUrl?: ExternalUrlOpener | undefined;
}

export function PlaylistScreen({
  services,
  playlistId,
  videoStore: explicitVideoStore,
  playlists = PLAYLISTS,
  enablePending = ENABLE_PENDING_PERMISSION_PLAYLISTS,
  personalUseTranscripts = PERSONAL_USE_TRANSCRIPTS,
  openExternalUrl,
}: PlaylistScreenProps) {
  const storage = useMemo(
    () => resolveVideoStorage(services, explicitVideoStore),
    [services, explicitVideoStore],
  );
  const shelf = useMemo(() => new VideoShelf(storage), [storage]);
  const transcripts = useMemo(() => new TranscriptStore(storage), [storage]);
  const places = useMemo(() => new PlaylistPlaceStore(storage), [storage]);

  const playlist = useMemo(
    () => playlistFor(playlistId, { all: playlists, enablePending }),
    [playlistId, playlists, enablePending],
  );
  const canonicalId = playlist?.youTubePlaylistId ?? playlist?.id ?? playlistId;

  const matchesCurrentPlaylist = (item: SavedItem): boolean => {
    if (item.kind !== 'playlist') return false;
    if (item.id === canonicalId || item.id === playlist?.id || item.id === playlistId) {
      return true;
    }
    if (playlist === null) return false;
    return playlistFor(item.id, { all: playlists, enablePending })?.id === playlist.id;
  };

  const [saved, setSaved] = useState(() => shelf.read().some(matchesCurrentPlaylist));
  const [status, setStatus] = useState<string | null>(null);
  const savingRef = useRef(false);

  useEffect(() => {
    setSaved(shelf.read().some(matchesCurrentPlaylist));
    setStatus(null);
    return videoStoreChanges(storage).subscribe(() => {
      setSaved(shelf.read().some(matchesCurrentPlaylist));
    });
  }, [storage, shelf, playlistId, canonicalId, playlist, playlists, enablePending]);

  const handleToggleSave = async (): Promise<void> => {
    if (savingRef.current) return;
    savingRef.current = true;
    try {
      const matchingIds = shelf
        .read()
        .filter(matchesCurrentPlaylist)
        .map((item) => item.id);
      if (matchingIds.length > 0) {
        const idsToRemove = new Set<string>([
          ...matchingIds,
          canonicalId,
          ...(playlist !== null ? [playlist.id] : []),
          playlistId,
        ]);
        for (const id of idsToRemove) {
          await shelf.remove('playlist', id);
        }
        setSaved(false);
        setStatus(VIDEO_WORDING.removed);
      } else {
        await shelf.save('playlist', canonicalId, services.clock.nowMs());
        setSaved(true);
        setStatus(VIDEO_WORDING.saved);
      }
    } finally {
      savingRef.current = false;
    }
  };

  const handleOpenItem = (item: VideoItem): void => {
    void places.save(canonicalId, item.videoId, { alternateId: playlist?.id });
    services.appNavigator.go({
      type: 'videoRoute',
      videoId: item.videoId,
      playlistId: canonicalId,
    });
  };

  const handleOpenInYouTube = async (): Promise<void> => {
    const url = youTubePlaylistUrl({
      playlistId: playlist !== null ? playlist.youTubePlaylistId : playlistId,
      title: playlist?.title,
    });
    const copied = await openExternalUrlWithFallback(url, {
      opener: openExternalUrl ?? services.externalUrlOpener,
    });
    if (copied) {
      setStatus(VIDEO_WORDING.youTubeLinkCopied);
    }
  };

  const items = playlist?.items ?? [];
  const currentIndex = playlist !== null ? places.indexFor(playlist) : -1;
  const totalMinutes = items.reduce((sum, item) => sum + item.minutes, 0);
  const saveLabel = saved ? VIDEO_WORDING.savedLabel : VIDEO_WORDING.save;
  const ctaLabel =
    items.length > 0
      ? VIDEO_WORDING.playlistAction({
          currentIndex: currentIndex >= 0 ? currentIndex : null,
          total: items.length,
        })
      : '';
  const ctaTarget = items[currentIndex >= 0 ? currentIndex : 0];

  return (
    <NocheScreen>
      <div data-testid="playlist-list" className="coqui-video-page">
        <header className="coqui-video-header">
          <VideoBackButton
            wrapTestId="playlist-back-wrap"
            label={VIDEO_WORDING.backToVideos}
            onPress={() => {
              services.appNavigator.back();
            }}
          />
          <button
            type="button"
            data-testid="playlist-save"
            data-saved={saved ? 'true' : 'false'}
            aria-pressed={saved}
            aria-label={saveLabel}
            className={`noche-pressable coqui-video-save-chip ${typeClass('button')}`}
            onClick={() => {
              void handleToggleSave();
            }}
          >
            <NocheIcon icon={saved ? 'check' : 'bookmark'} size={18} />
            <span className="coqui-video-ellipsis">{saveLabel}</span>
          </button>
        </header>

        {status !== null && (
          <div
            role="status"
            aria-live="polite"
            data-testid="playlist-save-status"
            className={`coqui-video-status-line ${typeClass('bodySmall')} coqui-video-label`}
          >
            {status}
          </div>
        )}

        <div className="coqui-video-playlist-body">
          <div className={`${typeClass('label')} coqui-video-label`}>
            {VIDEO_WORDING.playlistLabel}
          </div>
          <h1
            data-testid="playlist-title"
            className={`coqui-video-playlist-title ${typeClass('pageTitle')} coqui-video-text`}
          >
            {playlist?.title ?? (saved ? VIDEO_WORDING.savedPlaylist : VIDEO_WORDING.youTubePlaylist)}
          </h1>

          {playlist !== null && (
            <div className="coqui-video-playlist-credit">
              <div data-testid="playlist-channel" className={`${typeClass('body')} coqui-video-label`}>
                {playlist.creator}
              </div>
              <div
                data-testid="playlist-level-accent"
                className={`${typeClass('body')} coqui-video-label`}
              >
                {VIDEO_WORDING.levelAccent(playlist.cefrLevel, playlist.accent)}
              </div>
            </div>
          )}

          {playlist !== null && items.length > 0 && ctaTarget !== undefined ? (
            <>
              <div
                data-testid="playlist-count"
                className={`coqui-video-playlist-count ${typeClass('rowTitle')} coqui-video-text`}
              >
                {VIDEO_WORDING.playlistSummary(items.length, totalMinutes)}
              </div>
              <div data-testid="playlist-go-wrap" className="coqui-video-playlist-go">
                <StartButton
                  label={ctaLabel}
                  onPress={() => {
                    handleOpenItem(ctaTarget);
                  }}
                />
              </div>

              <h2
                className={`coqui-video-playlist-videos ${typeClass('label')} coqui-video-label`}
              >
                {VIDEO_WORDING.videosLabel}
              </h2>
              {items.map((item, idx) => {
                const isCurrent = idx === currentIndex;
                const hasSubs =
                  transcripts.read(item.videoId) !== null ||
                  bundledTranscriptAssetFor(playlist, item, personalUseTranscripts) !== null;
                const meta = VIDEO_WORDING.videoRowMeta({
                  minutes: item.minutes,
                  hasSubtitles: hasSubs,
                  isCurrent,
                });
                return (
                  <button
                    key={item.videoId}
                    type="button"
                    data-testid={`playlist-item-${String(idx)}`}
                    data-current={isCurrent ? 'true' : 'false'}
                    aria-current={isCurrent ? 'true' : undefined}
                    aria-label={`${String(idx + 1)}, ${item.title}, ${meta}`}
                    className="noche-pressable coqui-video-playlist-row"
                    onClick={() => {
                      handleOpenItem(item);
                    }}
                  >
                    <span
                      data-current={isCurrent ? 'true' : 'false'}
                      className={`coqui-video-index-num ${typeClass('bodySmall')}`}
                    >
                      {String(idx + 1)}
                    </span>
                    <YouTubeThumbnail
                      videoId={item.videoId}
                      width={80}
                      height={45}
                      borderRadius={8}
                      testId={`playlist-thumb-${item.videoId}`}
                    />
                    <span className="coqui-video-row-text">
                      <span className={`coqui-video-row-title ${typeClass('body')} coqui-video-text`}>
                        {item.title}
                      </span>
                      <span className={`${typeClass('bodySmall')} coqui-video-label`}>{meta}</span>
                    </span>
                  </button>
                );
              })}

              <div
                className={`coqui-video-playlist-attribution ${typeClass('bodySmall')} coqui-video-label`}
              >
                {playlist.attribution}
              </div>
            </>
          ) : (
            <div data-testid="playlist-empty-card" className="coqui-video-empty-card">
              <div className={`${typeClass('bodyLarge')} coqui-video-text`}>
                {VIDEO_WORDING.noQueueableVideos}
              </div>
              <button
                type="button"
                data-testid="playlist-open-youtube"
                aria-label={VIDEO_WORDING.openInYouTube}
                data-expand="true"
                className={`noche-pressable coqui-video-outline-pill ${typeClass('button')}`}
                onClick={() => {
                  void handleOpenInYouTube();
                }}
              >
                <span className="coqui-video-ellipsis">{VIDEO_WORDING.openInYouTube}</span>
                <NocheIcon icon="externalLink" size={16} />
              </button>
            </div>
          )}
        </div>

        <VideoLegalFooter testId="playlist-legal" />
      </div>
    </NocheScreen>
  );
}

interface StartButtonProps {
  readonly label: string;
  readonly onPress: () => void;
}

/** Start or Continue: the screen's one orange action, with a play mark in front of its label. */
function StartButton({ label, onPress }: StartButtonProps) {
  const granted = useNextAction(true, 'PlaylistScreen Start');
  return (
    <button
      type="button"
      data-look={granted ? 'next' : 'quiet'}
      aria-label={label}
      className={`noche-pressable coqui-video-next-fill coqui-video-start-btn ${typeClass('primarySmall')}`}
      onClick={onPress}
    >
      <NocheIcon icon="play" size={18} />
      <span className="coqui-video-ellipsis">{label}</span>
    </button>
  );
}
