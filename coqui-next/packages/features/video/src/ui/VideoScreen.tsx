import {
  addLearningMinutes,
  type AppNavigator,
  type ExternalUrlOpener,
  type KeyValueStore,
} from '@coqui/contracts';
import { NocheScreen, typeClass } from '@coqui/ui';
import type { CoquiServices } from '@coqui/wiring';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { PlayTimeCounter } from '../play-time.ts';
import { DEFAULT_VIDEO_PLAYBACK, type VideoPlayback, type VideoPlayerFactory, type VideoPlayerPort } from '../player/types.ts';
import { createYouTubePlayerPort } from '../player/youtube-port.ts';
import { PlaylistPlaceStore } from '../playlist-place.ts';
import {
  ENABLE_PENDING_PERMISSION_PLAYLISTS,
  PLAYLISTS,
  bundledTranscriptAssetFor,
  playlistFor,
  playlistIndexOf,
  transcriptAssetForVideo,
  type Playlist,
} from '../playlists/playlist-registry.ts';
import {
  ENABLE_AUTO_TRANSCRIPTS,
  PERSONAL_USE_TRANSCRIPTS,
  type AutoTranscriptProvider,
} from '../transcripts/auto-transcript.ts';
import { loadBundledTranscript } from '../transcripts/bundled-transcripts.ts';
import {
  TranscriptController,
  type TranscriptAssetLoader,
  type TranscriptOpenCard,
} from '../transcripts/transcript-controller.ts';
import { VideoShelf } from '../video-shelf.ts';
import { resolveVideoStorage } from '../video-storage.ts';
import { VideoWatchProgressStore } from '../video-watch-progress.ts';
import { VIDEO_WORDING } from '../wording.ts';
import { openExternalUrlWithFallback, youTubeVideoUrl } from '../youtube-urls.ts';
import { RemoveSubtitlesSheet } from './RemoveSubtitlesSheet.tsx';
import { TranscriptPanel } from './TranscriptPanel.tsx';
import {
  MIN_PLAYER_SIDE,
  VideoLandscapeLayout,
  computeSidewaysMetrics,
} from './VideoLandscapeLayout.tsx';
import {
  VideoPlaybackControls,
  VideoPlayerFailedBanner,
  VideoScreenHeader,
  resolveVideoBackLabel,
} from './VideoPlaybackControls.tsx';
import { VideoInfoSection, VideoLegalFooter, VideoQueueSection } from './VideoQueueSection.tsx';
import './video-styles.css';

export const VIDEO_SPEEDS = [0.75, 1, 1.25] as const;

interface PlaylistHandoff {
  readonly videoId: string;
  readonly playlistId: string | null;
  readonly rate: number;
  readonly autoPlay: boolean;
  readonly loop: boolean;
  readonly queueOpen: boolean;
}

const playlistHandoffs = new WeakMap<AppNavigator, PlaylistHandoff>();

export interface VideoScreenProps {
  readonly services: CoquiServices;
  readonly videoId: string;
  readonly videoStore?: KeyValueStore | undefined;
  readonly player?: VideoPlayerFactory | undefined;
  readonly playlistId?: string | null | undefined;
  readonly playlists?: readonly Playlist[] | undefined;
  readonly enablePending?: boolean | undefined;
  readonly personalUseTranscripts?: boolean | undefined;
  readonly autoTranscriptProvider?: AutoTranscriptProvider | null | undefined;
  readonly enableAutoTranscripts?: boolean | undefined;
  readonly autoFetchTranscript?: boolean | undefined;
  readonly loadAsset?: TranscriptAssetLoader | undefined;
  readonly openExternalUrl?: ExternalUrlOpener | undefined;
}

function useViewportSize(): { readonly width: number; readonly height: number } {
  const readSize = (): { readonly width: number; readonly height: number } => {
    if (typeof window === 'undefined') return { width: 400, height: 800 };
    return {
      width: window.innerWidth > 0 ? window.innerWidth : 400,
      height: window.innerHeight > 0 ? window.innerHeight : 800,
    };
  };
  const [size, setSize] = useState(readSize);
  useEffect(() => {
    if (typeof window === 'undefined') return;
    const onResize = (): void => {
      setSize(readSize());
    };
    window.addEventListener('resize', onResize);
    return () => {
      window.removeEventListener('resize', onResize);
    };
  }, []);
  return size;
}

function defaultPlayerFactory(services: CoquiServices): VideoPlayerFactory {
  return (videoId, opts) =>
    createYouTubePlayerPort(videoId, {
      captionLanguage: opts.captionLanguage,
      autoPlay: opts.autoPlay,
      isNative: services.appInfo.isIos || services.appInfo.isAndroid,
    });
}

export function VideoScreen(props: VideoScreenProps) {
  const {
    services,
    videoId,
    videoStore: explicitVideoStore,
    player: playerFactoryProp,
    playlistId = null,
    playlists = PLAYLISTS,
    enablePending = ENABLE_PENDING_PERMISSION_PLAYLISTS,
    personalUseTranscripts = PERSONAL_USE_TRANSCRIPTS,
    autoTranscriptProvider = null,
    enableAutoTranscripts = ENABLE_AUTO_TRANSCRIPTS,
    autoFetchTranscript = false,
    loadAsset = loadBundledTranscript,
    openExternalUrl,
  } = props;

  const storage = useMemo(
    () => resolveVideoStorage(services, explicitVideoStore),
    [services, explicitVideoStore],
  );
  const shelf = useMemo(() => new VideoShelf(storage), [storage]);
  const places = useMemo(() => new PlaylistPlaceStore(storage), [storage]);
  const watchProgress = useMemo(() => new VideoWatchProgressStore(storage), [storage]);

  const resolvedPlaylist = useMemo(() => {
    if (playlistId === null) return null;
    const candidate = playlistFor(playlistId, { all: playlists, enablePending });
    if (candidate === null || candidate.items.length === 0 || playlistIndexOf(candidate, videoId) < 0) {
      return null;
    }
    return candidate;
  }, [playlistId, playlists, enablePending, videoId]);

  const playlistSaveId = resolvedPlaylist?.youTubePlaylistId ?? resolvedPlaylist?.id ?? null;
  const currentIndex = resolvedPlaylist !== null ? playlistIndexOf(resolvedPlaylist, videoId) : -1;

  const bundledAsset = useMemo(() => {
    if (resolvedPlaylist !== null && currentIndex >= 0) {
      const item = resolvedPlaylist.items[currentIndex];
      if (item !== undefined) {
        return bundledTranscriptAssetFor(resolvedPlaylist, item, personalUseTranscripts);
      }
    }
    return transcriptAssetForVideo(videoId, {
      all: playlists,
      enablePending,
      personalUseTranscripts,
    });
  }, [resolvedPlaylist, currentIndex, personalUseTranscripts, videoId, playlists, enablePending]);

  const handoffRef = useRef<PlaylistHandoff | null | undefined>(undefined);
  if (handoffRef.current === undefined) {
    const taken = playlistHandoffs.get(services.appNavigator) ?? null;
    playlistHandoffs.delete(services.appNavigator);
    const canonical = resolvedPlaylist?.youTubePlaylistId ?? playlistId;
    handoffRef.current =
      taken !== null &&
      taken.videoId === videoId &&
      (taken.playlistId === canonical || taken.playlistId === playlistId)
        ? taken
        : null;
  }

  const [playback, setPlayback] = useState<VideoPlayback>(() => ({
    ...DEFAULT_VIDEO_PLAYBACK,
    rate: handoffRef.current?.rate ?? 1,
  }));
  const [loop, setLoop] = useState(() => handoffRef.current?.loop ?? false);
  const [queueOpen, setQueueOpen] = useState(() => handoffRef.current?.queueOpen ?? false);
  const [videoSaved, setVideoSaved] = useState(() =>
    shelf.read().some((item) => item.kind === 'video' && item.id === videoId),
  );
  const [saveFeedback, setSaveFeedback] = useState<string | null>(null);
  const [playerAttempt, setPlayerAttempt] = useState(0);
  const [confirmingRemove, setConfirmingRemove] = useState(false);

  const playbackRef = useRef(playback);
  playbackRef.current = playback;
  const loopRef = useRef(loop);
  loopRef.current = loop;
  const positionRef = useRef(0);
  const seekCountRef = useRef(0);
  const sampleSeqRef = useRef(0);
  const savingVideoRef = useRef(false);
  const wasPlayingBeforeWordRef = useRef(false);
  const pendingWordPauseRef = useRef(false);
  const removeResolverRef = useRef<((confirmed: boolean) => void) | null>(null);
  const playedRef = useRef<PlayTimeCounter>(new PlayTimeCounter(() => services.clock.nowMs()));

  const [transcript] = useState(
    () =>
      new TranscriptController({
        services,
        videoId,
        videoStore: storage,
        bundledAsset,
        loadAsset,
        provider: autoTranscriptProvider,
        autoEnabled: enableAutoTranscripts,
        autoFetch: autoFetchTranscript,
      }),
  );

  useEffect(() => {
    transcript.configure({
      services,
      videoId,
      videoStore: storage,
      bundledAsset,
      loadAsset,
      provider: autoTranscriptProvider,
      autoEnabled: enableAutoTranscripts,
      autoFetch: autoFetchTranscript,
    });
  }, [
    transcript,
    services,
    videoId,
    storage,
    bundledAsset,
    loadAsset,
    autoTranscriptProvider,
    enableAutoTranscripts,
    autoFetchTranscript,
  ]);

  useEffect(() => {
    return () => {
      transcript.dispose();
    };
  }, [transcript]);

  const [, setTranscriptTick] = useState(0);
  useEffect(() => {
    return transcript.changes.subscribe(() => {
      setTranscriptTick((prev) => prev + 1);
    });
  }, [transcript]);

  const playerFactory = useMemo(
    () => playerFactoryProp ?? defaultPlayerFactory(services),
    [playerFactoryProp, services],
  );

  const [playerPort, setPlayerPort] = useState<VideoPlayerPort>(() => {
    const port = playerFactory(videoId, {
      captionLanguage: services.language.code,
      autoPlay: handoffRef.current?.autoPlay ?? false,
    });
    if ((handoffRef.current?.rate ?? 1) !== 1) {
      void port.setRate(handoffRef.current?.rate ?? 1);
    }
    return port;
  });

  const firstVideoIdRef = useRef(videoId);
  const firstAttemptRef = useRef(playerAttempt);
  useEffect(() => {
    if (firstVideoIdRef.current === videoId && firstAttemptRef.current === playerAttempt) {
      return;
    }
    firstVideoIdRef.current = videoId;
    firstAttemptRef.current = playerAttempt;
    const rate = playbackRef.current.rate;
    const nextPort = playerFactory(videoId, {
      captionLanguage: services.language.code,
      autoPlay: false,
    });
    if (rate !== 1) {
      void nextPort.setRate(rate);
    }
    setPlayerPort((prev) => {
      void prev.close();
      return nextPort;
    });
  }, [videoId, playerAttempt, playerFactory, services.language.code]);

  useEffect(() => {
    if (resolvedPlaylist !== null && playlistSaveId !== null) {
      void places.save(playlistSaveId, videoId, { alternateId: resolvedPlaylist.id });
    }
    setVideoSaved(shelf.read().some((item) => item.kind === 'video' && item.id === videoId));
    setSaveFeedback(null);
  }, [resolvedPlaylist, playlistSaveId, videoId, places, shelf]);

  const recordWatchProgress = useCallback(
    (completed = false, pb?: VideoPlayback): void => {
      const current = pb ?? playbackRef.current;
      const durationSec =
        current.durationMs > 0 ? Math.floor(current.durationMs / 1000) : null;
      const pos = positionRef.current;
      const posSec = Number.isFinite(pos) && pos > 0 ? Math.floor(pos) : 0;
      const watchedSec =
        completed && durationSec !== null ? Math.max(posSec, durationSec) : posSec;
      void watchProgress
        .record(videoId, {
          watchedSeconds: watchedSec,
          durationSeconds: durationSec,
          completed,
          title: current.title,
        })
        .catch(() => undefined);
    },
    [watchProgress, videoId],
  );

  const flushMinutesAndProgress = useCallback((): void => {
    const minutes = playedRef.current.takeMinutes();
    if (minutes > 0) {
      addLearningMinutes(services.progressStore, minutes);
    }
    recordWatchProgress(false);
  }, [services.progressStore, recordWatchProgress]);

  useEffect(() => {
    const readPosition = async (options?: {
      readonly closing?: boolean | undefined;
      readonly rate?: number | undefined;
      readonly endedDurationMs?: number | undefined;
    }): Promise<void> => {
      const seek = seekCountRef.current;
      let at: number;
      try {
        at = await playerPort.currentSeconds();
      } catch {
        return;
      }
      if (seek !== seekCountRef.current || !Number.isFinite(at)) return;
      positionRef.current = at;
      transcript.setPositionSeconds(at);
      const closing = options?.closing === true;
      const endedMs = options?.endedDurationMs;
      const sampleSeconds =
        closing && endedMs !== undefined && endedMs > 0
          ? Math.max(at, endedMs / 1000)
          : at;
      transcript.recordPlaybackSample({
        seq: ++sampleSeqRef.current,
        seconds: sampleSeconds,
        playing: !closing && playbackRef.current.state === 'playing',
        rate: options?.rate ?? playbackRef.current.rate,
        nowMs: services.clock.nowMs(),
        closing,
      });
    };

    let pollTimer: ReturnType<typeof setInterval> | null = null;
    let tickTimer: ReturnType<typeof setInterval> | null = null;

    const clearTimers = (): void => {
      if (pollTimer !== null) {
        clearInterval(pollTimer);
        pollTimer = null;
      }
      if (tickTimer !== null) {
        clearInterval(tickTimer);
        tickTimer = null;
      }
    };

    const unsub = playerPort.changes.subscribe((next) => {
      const wasState = playbackRef.current.state;
      const wasRate = playbackRef.current.rate;
      const wasTitle = playbackRef.current.title;
      const wasDuration = playbackRef.current.durationMs;
      playbackRef.current = next;

      playedRef.current.setPlaying(next.state === 'playing');
      if (next.state !== 'playing' && wasState === 'playing') {
        flushMinutesAndProgress();
      }
      if (next.state === 'ended') {
        recordWatchProgress(true, next);
      } else if (
        (next.title.trim() !== '' && next.title !== wasTitle) ||
        (next.durationMs > 0 && next.durationMs !== wasDuration)
      ) {
        recordWatchProgress(false, next);
      }

      const closingFromPlaying = wasState === 'playing' && next.state !== 'playing';
      void readPosition({
        closing: closingFromPlaying,
        rate: next.state === 'playing' ? next.rate : wasRate,
        endedDurationMs: next.state === 'ended' ? next.durationMs : undefined,
      });

      if (next.state === 'playing') {
        pollTimer ??= setInterval(() => {
          void readPosition();
        }, 500);
        tickTimer ??= setInterval(() => {
          flushMinutesAndProgress();
        }, 15_000);
      } else {
        clearTimers();
      }

      if (next.state !== 'playing' && next.state !== 'buffering') {
        pendingWordPauseRef.current = false;
      } else if (next.state === 'playing' && !pendingWordPauseRef.current) {
        wasPlayingBeforeWordRef.current = false;
      }

      if (next.state === 'ended' && wasState !== 'ended' && loopRef.current) {
        void playerPort.seekTo(0).then(() => {
          seekCountRef.current += 1;
          positionRef.current = 0;
          transcript.setPositionSeconds(0);
          transcript.recordPlaybackSample({
            seq: ++sampleSeqRef.current,
            seconds: 0,
            playing: false,
            rate: playbackRef.current.rate,
            nowMs: services.clock.nowMs(),
            seek: true,
          });
          return playerPort.play();
        });
      }
      setPlayback(next);
    });

    return () => {
      unsub();
      clearTimers();
      playedRef.current.setPlaying(false);
      flushMinutesAndProgress();
      void playerPort.close();
    };
  }, [playerPort, services.clock, transcript, flushMinutesAndProgress, recordWatchProgress]);

  const seekFromTranscript = (seconds: number): void => {
    wasPlayingBeforeWordRef.current = false;
    pendingWordPauseRef.current = false;
    seekCountRef.current += 1;
    positionRef.current = seconds;
    transcript.setPositionSeconds(seconds);
    transcript.recordPlaybackSample({
      seq: ++sampleSeqRef.current,
      seconds,
      playing: playbackRef.current.state === 'playing',
      rate: playbackRef.current.rate,
      nowMs: services.clock.nowMs(),
      seek: true,
    });
    void playerPort.seekTo(seconds);
  };

  const handleBack5 = async (): Promise<void> => {
    wasPlayingBeforeWordRef.current = false;
    pendingWordPauseRef.current = false;
    let at = positionRef.current;
    try {
      at = await playerPort.currentSeconds();
    } catch {
      // Keep last known position.
    }
    const target = Math.max(0, at - 5);
    seekCountRef.current += 1;
    positionRef.current = target;
    transcript.setPositionSeconds(target);
    transcript.recordPlaybackSample({
      seq: ++sampleSeqRef.current,
      seconds: target,
      playing: playbackRef.current.state === 'playing',
      rate: playbackRef.current.rate,
      nowMs: services.clock.nowMs(),
      seek: true,
    });
    await playerPort.seekTo(target);
  };

  const handleNextSpeed = (): void => {
    const idx = VIDEO_SPEEDS.indexOf(playback.rate as (typeof VIDEO_SPEEDS)[number]);
    const nextRate = VIDEO_SPEEDS[(idx + 1) % VIDEO_SPEEDS.length] ?? 1;
    setPlayback((prev) => ({ ...prev, rate: nextRate }));
    void playerPort.setRate(nextRate);
  };

  const handleToggleSaveVideo = async (): Promise<void> => {
    if (savingVideoRef.current) return;
    savingVideoRef.current = true;
    try {
      const already = shelf.read().some((item) => item.kind === 'video' && item.id === videoId);
      if (already) {
        await shelf.remove('video', videoId);
        setVideoSaved(false);
        setSaveFeedback(VIDEO_WORDING.removed);
      } else {
        await shelf.save('video', videoId, services.clock.nowMs());
        setVideoSaved(true);
        setSaveFeedback(VIDEO_WORDING.saved);
        recordWatchProgress(false);
      }
    } finally {
      savingVideoRef.current = false;
    }
  };

  const handleRetryPlayer = (): void => {
    wasPlayingBeforeWordRef.current = false;
    pendingWordPauseRef.current = false;
    playedRef.current.setPlaying(false);
    flushMinutesAndProgress();
    playedRef.current = new PlayTimeCounter(() => services.clock.nowMs());
    seekCountRef.current += 1;
    positionRef.current = 0;
    transcript.setPositionSeconds(0);
    setPlayback({ ...DEFAULT_VIDEO_PLAYBACK, rate: playbackRef.current.rate });
    setPlayerAttempt((prev) => prev + 1);
  };

  const handleOpenInYouTube = async (): Promise<void> => {
    const url = youTubeVideoUrl(videoId, playlistSaveId);
    const copied = await openExternalUrlWithFallback(url, {
      opener: openExternalUrl ?? services.externalUrlOpener,
    });
    if (copied) {
      setSaveFeedback(VIDEO_WORDING.youTubeLinkCopied);
    }
  };

  const handleSelectPlaylistIndex = (index: number): void => {
    if (resolvedPlaylist === null || index < 0 || index >= resolvedPlaylist.items.length || index === currentIndex) {
      return;
    }
    const targetItem = resolvedPlaylist.items[index];
    if (targetItem === undefined) return;
    const listId = resolvedPlaylist.youTubePlaylistId ?? playlistId;
    playlistHandoffs.set(services.appNavigator, {
      videoId: targetItem.videoId,
      playlistId: listId,
      rate: playback.rate,
      autoPlay: true,
      loop,
      queueOpen,
    });
    services.appNavigator.go({
      type: 'videoRoute',
      videoId: targetItem.videoId,
      playlistId: listId,
    });
  };

  const confirmRemoveSubtitles = (): Promise<boolean> => {
    if (removeResolverRef.current !== null) return Promise.resolve(false);
    return new Promise((resolve) => {
      removeResolverRef.current = resolve;
      setConfirmingRemove(true);
    });
  };

  const finishRemovePrompt = (confirmed: boolean): void => {
    const resolver = removeResolverRef.current;
    removeResolverRef.current = null;
    setConfirmingRemove(false);
    resolver?.(confirmed);
  };

  const selectWordInLandscape = (card: TranscriptOpenCard): void => {
    if (playback.state === 'playing' || playback.state === 'buffering') {
      wasPlayingBeforeWordRef.current = true;
      pendingWordPauseRef.current = true;
      void playerPort.pause();
    }
    transcript.showCard(card);
  };

  const closeWordCard = (): void => {
    const resume = wasPlayingBeforeWordRef.current;
    wasPlayingBeforeWordRef.current = false;
    pendingWordPauseRef.current = false;
    transcript.closeCard();
    if (resume) {
      void playerPort.play();
    }
  };

  const playOrPauseInLandscape = (): void => {
    wasPlayingBeforeWordRef.current = false;
    pendingWordPauseRef.current = false;
    if (playback.state === 'playing') {
      void playerPort.pause();
    } else {
      if (transcript.card !== null) transcript.closeCard();
      void playerPort.play();
    }
  };

  const replayLineInLandscape = (seconds: number): void => {
    wasPlayingBeforeWordRef.current = false;
    pendingWordPauseRef.current = false;
    if (transcript.card !== null) transcript.closeCard();
    seekFromTranscript(seconds);
    void playerPort.play();
  };

  const fallbackItem =
    resolvedPlaylist !== null && currentIndex >= 0 ? resolvedPlaylist.items[currentIndex] : undefined;
  const infoTitle = playback.title !== '' ? playback.title : (fallbackItem?.title ?? '');
  const infoAuthor = playback.author !== '' ? playback.author : (resolvedPlaylist?.creator ?? '');
  const totalMinutes =
    playback.durationMs > 0 ? Math.ceil(playback.durationMs / 60_000) : null;
  const backSemanticLabel = resolveVideoBackLabel(
    resolvedPlaylist !== null,
    services.language.a11yWords,
  );

  const viewport = useViewportSize();
  const sideways = computeSidewaysMetrics(viewport.width, viewport.height);
  const portraitWidth = Math.min(viewport.width, 720);
  const naturalPlayerHeight = Math.max(MIN_PLAYER_SIDE, (portraitWidth * 9) / 16);
  const playerBox = (
    <div
      data-testid="video-player"
      className="coqui-video-player-frame"
      style={
        sideways !== null
          ? {
              width: `${String(sideways.playerWidth)}px`,
              height: `${String(sideways.playerHeight)}px`,
            }
          : {
              width: '100%',
              maxWidth: `${String(portraitWidth)}px`,
              minHeight: `${String(Math.round(naturalPlayerHeight))}px`,
            }
      }
    >
      {playerPort.view({
        aspectRatio: sideways !== null ? sideways.playerWidth / sideways.playerHeight : 16 / 9,
        minSidePx: MIN_PLAYER_SIDE,
      })}
    </div>
  );

  return (
    <NocheScreen className="coqui-video-lesson-shell">
      {sideways !== null ? (
        <VideoLandscapeLayout
          metrics={sideways}
          playerBox={playerBox}
          transcript={transcript}
          playing={playback.state === 'playing'}
          failed={playback.state === 'failed'}
          rate={playback.rate}
          loop={loop}
          videoSaved={videoSaved}
          title={infoTitle}
          author={infoAuthor}
          totalMinutes={totalMinutes}
          playlist={resolvedPlaylist}
          currentIndex={currentIndex}
          backSemanticLabel={backSemanticLabel}
          saveFeedback={saveFeedback}
          confirmingRemove={confirmingRemove}
          onBack={() => { services.appNavigator.back(); }}
          onOpenInYouTube={() => {
            void handleOpenInYouTube();
          }}
          onPlayOrPause={playOrPauseInLandscape}
          onBack5={() => {
            void handleBack5();
          }}
          onNextSpeed={handleNextSpeed}
          onToggleLoop={() => {
            setLoop((prev) => !prev);
          }}
          onToggleSaveVideo={() => {
            void handleToggleSaveVideo();
          }}
          onRetry={handleRetryPlayer}
          onSelectIndex={handleSelectPlaylistIndex}
          onSelectWord={selectWordInLandscape}
          onCloseCard={closeWordCard}
          onReplayLine={replayLineInLandscape}
          onGenerate={() => {
            void transcript.generate();
          }}
          onRequestRemoveSubtitles={() => {
            void transcript.requestRemove(confirmRemoveSubtitles);
          }}
          onConfirmRemoveSubtitles={() => {
            finishRemovePrompt(true);
          }}
          onCancelRemoveSubtitles={() => {
            finishRemovePrompt(false);
          }}
        />
      ) : (
        <div className="coqui-video-page coqui-video-stack">
          <div className="coqui-video-pinned-header">
            <VideoScreenHeader
              backLabel={backSemanticLabel}
              onBack={() => { services.appNavigator.back(); }}
            />
            {playerBox}
          </div>

          {confirmingRemove && (
            <div className="coqui-video-remove-overlay">
              <RemoveSubtitlesSheet
                onConfirm={() => {
                  finishRemovePrompt(true);
                }}
                onCancel={() => {
                  finishRemovePrompt(false);
                }}
              />
            </div>
          )}

          {playback.state === 'failed' && (
            <VideoPlayerFailedBanner
              onRetry={handleRetryPlayer}
              onOpenInYouTube={() => {
                void handleOpenInYouTube();
              }}
            />
          )}

          <VideoPlaybackControls
            rate={playback.rate}
            loop={loop}
            videoSaved={videoSaved}
            onBack5={() => {
              void handleBack5();
            }}
            onNextSpeed={handleNextSpeed}
            onToggleLoop={() => {
              setLoop((prev) => !prev);
            }}
            onToggleSaveVideo={() => {
              void handleToggleSaveVideo();
            }}
          />

          {saveFeedback !== null && (
            <div
              role="status"
              aria-live="polite"
              data-testid="video-save-status"
              className={`coqui-video-section ${typeClass('bodySmall')} coqui-video-label`}
            >
              {saveFeedback}
            </div>
          )}

          <TranscriptPanel
            controller={transcript}
            onSeek={seekFromTranscript}
            confirmRemove={confirmRemoveSubtitles}
            onCloseCard={closeWordCard}
          />

          <VideoInfoSection
            title={infoTitle}
            author={infoAuthor}
            totalMinutes={totalMinutes}
          />

          {resolvedPlaylist !== null && (
            <VideoQueueSection
              playlist={resolvedPlaylist}
              currentIndex={currentIndex}
              queueOpen={queueOpen}
              onToggleQueue={() => {
                setQueueOpen((prev) => !prev);
              }}
              onSelectIndex={handleSelectPlaylistIndex}
            />
          )}

          <VideoLegalFooter />
        </div>
      )}
    </NocheScreen>
  );
}
