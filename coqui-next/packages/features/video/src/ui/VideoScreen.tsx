import {
  addLearningMinutes,
  type AppNavigator,
  type ExternalUrlOpener,
  type KeyValueStore,
} from '@coqui/contracts';
import { NocheScreen, typeClass } from '@coqui/ui';
import type { CoquiServices } from '@coqui/wiring';
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { PlayTimeCounter } from '../play-time.ts';
import type { IsolatedYouTubeWebViewBridge } from '../player/native-webview-port.ts';
import { DEFAULT_VIDEO_PLAYBACK, type VideoPlayback, type VideoPlayerFactory, type VideoPlayerPort } from '../player/types.ts';
import { createYouTubePlayerPort, resolveIsolatedYouTubeBridge } from '../player/youtube-port.ts';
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
import { MIN_PLAYER_SIDE, computePortraitPlayerSize } from './player-size.ts';
import { useScreenBox } from './useScreenBox.ts';
import {
  VideoLandscapeSidePanel,
  VideoLandscapeStrip,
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
  readonly nativeBridge?: IsolatedYouTubeWebViewBridge | undefined;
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

function defaultPlayerFactory(
  isNative: boolean,
  nativeBridge: IsolatedYouTubeWebViewBridge | undefined,
): VideoPlayerFactory {
  return (videoId, opts) =>
    createYouTubePlayerPort(videoId, {
      captionLanguage: opts.captionLanguage,
      autoPlay: opts.autoPlay,
      isNative,
      nativeBridge,
    });
}

export function VideoScreen(props: VideoScreenProps) {
  const {
    services,
    videoId,
    videoStore: explicitVideoStore,
    player: playerFactoryProp,
    nativeBridge: explicitNativeBridge,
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

  const [, setTranscriptTick] = useState(0);
  useEffect(() => {
    const unsub = transcript.changes.subscribe(() => {
      setTranscriptTick((prev) => prev + 1);
    });
    transcript.reconnect();
    return () => {
      unsub();
      transcript.dispose();
    };
  }, [transcript]);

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

  const isNative = services.appInfo.isIos || services.appInfo.isAndroid;
  const resolvedNativeBridge = useMemo(
    () => resolveIsolatedYouTubeBridge(services, explicitNativeBridge),
    [services, explicitNativeBridge],
  );
  const effectiveFactory = useMemo(
    () => playerFactoryProp ?? defaultPlayerFactory(isNative, resolvedNativeBridge),
    [playerFactoryProp, isNative, resolvedNativeBridge],
  );

  const [activePort, setActivePort] = useState<VideoPlayerPort | null>(null);
  const playerRef = useRef<VideoPlayerPort | null>(null);
  const videoIdRef = useRef(videoId);
  const loadedVideoIdRef = useRef(videoId);
  const rateRef = useRef(playback.rate);
  rateRef.current = playback.rate;

  useEffect(() => {
    if (resolvedPlaylist !== null && playlistSaveId !== null) {
      void places.save(playlistSaveId, videoId, { alternateId: resolvedPlaylist.id });
    }
    setVideoSaved(shelf.read().some((item) => item.kind === 'video' && item.id === videoId));
    setSaveFeedback(null);
  }, [resolvedPlaylist, playlistSaveId, videoId, places, shelf]);

  const recordWatchProgress = useCallback(
    (completed = false, pb?: VideoPlayback, targetVideoId?: string): void => {
      const id = targetVideoId ?? videoIdRef.current;
      const current = pb ?? playbackRef.current;
      const durationSec =
        current.durationMs > 0 ? Math.floor(current.durationMs / 1000) : null;
      const pos = positionRef.current;
      const posSec = Number.isFinite(pos) && pos > 0 ? Math.floor(pos) : 0;
      const watchedSec =
        completed && durationSec !== null ? Math.max(posSec, durationSec) : posSec;
      void watchProgress
        .record(id, {
          watchedSeconds: watchedSec,
          durationSeconds: durationSec,
          completed,
          title: current.title,
        })
        .catch(() => undefined);
    },
    [watchProgress],
  );

  const flushMinutesAndProgress = useCallback(
    (targetVideoId?: string): void => {
      const minutes = playedRef.current.takeMinutes();
      if (minutes > 0) {
        addLearningMinutes(services.progressStore, minutes);
      }
      recordWatchProgress(false, undefined, targetVideoId);
    },
    [services.progressStore, recordWatchProgress],
  );

  const languageCode = services.language.code;

  useEffect(() => {
    const currentVideoId = videoIdRef.current;
    loadedVideoIdRef.current = currentVideoId;
    const handoff = handoffRef.current ?? null;
    const initialAutoPlay =
      playerAttempt === 0 &&
      handoff !== null &&
      handoff.videoId === currentVideoId
        ? handoff.autoPlay
        : false;
    const port = effectiveFactory(currentVideoId, {
      captionLanguage: languageCode,
      autoPlay: initialAutoPlay,
    });
    playerRef.current = port;
    setActivePort(port);

    const readPosition = async (options?: {
      readonly closing?: boolean | undefined;
      readonly rate?: number | undefined;
      readonly endedDurationMs?: number | undefined;
    }): Promise<void> => {
      const seek = seekCountRef.current;
      let at: number;
      try {
        at = await port.currentSeconds();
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

    const unsub = port.changes.subscribe((next) => {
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
        void port.seekTo(0).then(() => {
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
          return port.play();
        });
      }
      setPlayback(next);
    });

    const initialRate = rateRef.current;
    if (initialRate !== 1) {
      void port.setRate(initialRate);
    }

    return () => {
      unsub();
      clearTimers();
      playedRef.current.setPlaying(false);
      flushMinutesAndProgress();
      if (playerRef.current === port) {
        playerRef.current = null;
      }
      setActivePort((prev) => (prev === port ? null : prev));
      void port.close();
    };
  }, [
    playerAttempt,
    effectiveFactory,
    languageCode,
    services.clock,
    transcript,
    flushMinutesAndProgress,
    recordWatchProgress,
  ]);

  useEffect(() => {
    if (loadedVideoIdRef.current === videoId) return;
    const previousVideoId = loadedVideoIdRef.current;
    playedRef.current.setPlaying(false);
    flushMinutesAndProgress(previousVideoId);
    playedRef.current = new PlayTimeCounter(() => services.clock.nowMs());
    wasPlayingBeforeWordRef.current = false;
    pendingWordPauseRef.current = false;
    seekCountRef.current += 1;
    positionRef.current = 0;
    transcript.setPositionSeconds(0);
    loadedVideoIdRef.current = videoId;
    videoIdRef.current = videoId;
    const currentRate = rateRef.current;
    setPlayback({ ...DEFAULT_VIDEO_PLAYBACK, rate: currentRate });
    const port = playerRef.current;
    if (port !== null) {
      void port.loadVideo(videoId);
      if (currentRate !== 1) {
        void port.setRate(currentRate);
      }
    }
  }, [videoId, transcript, services.clock, flushMinutesAndProgress]);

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
    const port = playerRef.current;
    if (port !== null) {
      void port.seekTo(seconds);
    }
  };

  const handleBack5 = async (): Promise<void> => {
    const port = playerRef.current;
    if (port === null) return;
    wasPlayingBeforeWordRef.current = false;
    pendingWordPauseRef.current = false;
    let at = positionRef.current;
    try {
      at = await port.currentSeconds();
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
    await port.seekTo(target);
  };

  const handleNextSpeed = (): void => {
    const idx = VIDEO_SPEEDS.indexOf(playback.rate as (typeof VIDEO_SPEEDS)[number]);
    const nextRate = VIDEO_SPEEDS[(idx + 1) % VIDEO_SPEEDS.length] ?? 1;
    setPlayback((prev) => ({ ...prev, rate: nextRate }));
    const port = playerRef.current;
    if (port !== null) {
      void port.setRate(nextRate);
    }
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

  const removeTriggerRef = useRef<HTMLElement | null>(null);
  useEffect(() => {
    if (confirmingRemove) return;
    const trigger = removeTriggerRef.current;
    removeTriggerRef.current = null;
    if (trigger !== null && trigger.isConnected) trigger.focus();
  }, [confirmingRemove]);

  const confirmRemoveSubtitles = (): Promise<boolean> => {
    if (removeResolverRef.current !== null) return Promise.resolve(false);
    return new Promise((resolve) => {
      removeResolverRef.current = resolve;
      removeTriggerRef.current = document.activeElement instanceof HTMLElement ? document.activeElement : null;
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
      const port = playerRef.current;
      if (port !== null) {
        void port.pause();
      }
    }
    transcript.showCard(card);
  };

  const closeWordCard = (): void => {
    const resume = wasPlayingBeforeWordRef.current;
    wasPlayingBeforeWordRef.current = false;
    pendingWordPauseRef.current = false;
    transcript.closeCard();
    if (resume) {
      const port = playerRef.current;
      if (port !== null) {
        void port.play();
      }
    }
  };

  const playOrPauseInLandscape = (): void => {
    wasPlayingBeforeWordRef.current = false;
    pendingWordPauseRef.current = false;
    const port = playerRef.current;
    if (playback.state === 'playing') {
      if (port !== null) {
        void port.pause();
      }
    } else {
      if (transcript.card !== null) transcript.closeCard();
      if (port !== null) {
        void port.play();
      }
    }
  };

  const replayLineInLandscape = (seconds: number): void => {
    wasPlayingBeforeWordRef.current = false;
    pendingWordPauseRef.current = false;
    if (transcript.card !== null) transcript.closeCard();
    seekFromTranscript(seconds);
    const port = playerRef.current;
    if (port !== null) {
      void port.play();
    }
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

  const { ref: layoutRef, box } = useScreenBox();
  const sideways = computeSidewaysMetrics(box.width, box.height);
  const portrait = computePortraitPlayerSize(box);
  const canPin = sideways === null && portrait.canPin;
  const playerView =
    activePort?.view({
      aspectRatio: sideways !== null ? sideways.playerWidth / sideways.playerHeight : 16 / 9,
      minSidePx: MIN_PLAYER_SIDE,
    }) ?? null;

  // The pinned remove prompt sits right under the pinned header and player.
  const stageRef = useRef<HTMLDivElement | null>(null);
  const [overlayTop, setOverlayTop] = useState(0);
  const pinnedPrompt = confirmingRemove && canPin;
  useLayoutEffect(() => {
    if (!pinnedPrompt) return;
    setOverlayTop(stageRef.current?.getBoundingClientRect().bottom ?? 0);
  }, [pinnedPrompt, box.width, box.height]);

  const removePrompt = (inline: boolean) => (
    <RemoveSubtitlesSheet
      inline={inline}
      modal={!inline}
      onConfirm={() => {
        finishRemovePrompt(true);
      }}
      onCancel={() => {
        finishRemovePrompt(false);
      }}
    />
  );

  return (
    <NocheScreen className="coqui-video-lesson-shell">
      <div
        ref={layoutRef}
        data-testid={sideways !== null ? 'video-landscape' : 'video-portrait'}
        className={
          sideways !== null
            ? 'coqui-video-screen-layout coqui-video-screen-layout--landscape'
            : 'coqui-video-screen-layout coqui-video-screen-layout--portrait'
        }
        style={
          sideways !== null
            ? { blockSize: `${String(box.height)}px` }
            : { maxInlineSize: `${String(portrait.columnWidth)}px` }
        }
      >
        <div
          ref={stageRef}
          inert={pinnedPrompt}
          className={
            sideways !== null
              ? 'coqui-video-stage-column coqui-video-stage-column--landscape'
              : canPin
                ? 'coqui-video-stage-column coqui-video-stage-column--pinned'
                : 'coqui-video-stage-column'
          }
          style={sideways !== null ? { width: `${String(sideways.playerWidth)}px` } : undefined}
        >
          {sideways !== null ? null : (
            <VideoScreenHeader
              backLabel={backSemanticLabel}
              onBack={() => { services.appNavigator.back(); }}
            />
          )}
          <div
            key="video-player"
            data-testid="video-player"
            className="coqui-video-player-frame"
            style={
              sideways !== null
                ? {
                    width: `${String(sideways.playerWidth)}px`,
                    height: `${String(sideways.playerHeight)}px`,
                  }
                : {
                    width: `${String(portrait.playerWidth)}px`,
                    height: `${String(portrait.playerHeight)}px`,
                  }
            }
          >
            {playerView}
          </div>
          {sideways !== null ? (
            <VideoLandscapeStrip
              transcript={transcript}
              onSelectWord={selectWordInLandscape}
              onReplayLine={replayLineInLandscape}
              onGenerate={() => {
                void transcript.generate();
              }}
            />
          ) : null}
        </div>

        <div
          data-testid={sideways !== null ? 'video-landscape-panel' : 'video-scroll'}
          inert={pinnedPrompt}
          className={
            sideways !== null
              ? 'coqui-video-content-column coqui-video-content-column--landscape'
              : 'coqui-video-content-column coqui-video-content-column--portrait'
          }
        >
          {sideways !== null ? (
            <VideoLandscapeSidePanel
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
              onCloseCard={closeWordCard}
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
            <>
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
                  className={`coqui-video-save-feedback ${typeClass('bodySmall')} coqui-video-label`}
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

              {confirmingRemove && !canPin && (
                <div className="coqui-video-inline-remove">{removePrompt(true)}</div>
              )}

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
            </>
          )}
        </div>
      </div>

      {pinnedPrompt && (
        <div
          data-testid="transcript-remove-overlay"
          className="coqui-video-remove-overlay"
          style={overlayTop > 0 ? { paddingBlockStart: `${String(overlayTop)}px` } : undefined}
          onKeyDown={(event) => {
            if (event.key !== 'Escape') return;
            event.preventDefault();
            finishRemovePrompt(false);
          }}
        >
          <button
            type="button"
            data-testid="transcript-remove-scrim"
            aria-label={VIDEO_WORDING.cancel}
            tabIndex={-1}
            className="coqui-video-scrim"
            onClick={() => {
              finishRemovePrompt(false);
            }}
          />
          <div
            className="coqui-video-sheet-slot"
            style={{ maxInlineSize: `${String(portrait.columnWidth)}px` }}
          >
            {removePrompt(false)}
          </div>
        </div>
      )}
    </NocheScreen>
  );
}
