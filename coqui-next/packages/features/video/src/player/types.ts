import type { Subscribable } from '@coqui/contracts';
import type { ReactNode } from 'react';

/** What the player is doing, as far as Coquí cares. */
export const VIDEO_PLAY_STATES = [
  'waiting',
  'playing',
  'paused',
  'buffering',
  'ended',
  'failed',
] as const;

export type VideoPlayState = (typeof VIDEO_PLAY_STATES)[number];

/** One moment of the player: state, speed, and what YouTube says about the video. */
export interface VideoPlayback {
  readonly state: VideoPlayState;
  readonly rate: number;
  readonly title: string;
  readonly author: string;
  /** Zero until YouTube knows it. */
  readonly durationMs: number;
}

export const DEFAULT_VIDEO_PLAYBACK: VideoPlayback = Object.freeze({
  state: 'waiting',
  rate: 1,
  title: '',
  author: '',
  durationMs: 0,
});

export interface VideoPlayerViewProps {
  readonly aspectRatio: number;
  readonly minSidePx?: number | undefined;
}

/** The commands Coquí's controls give the player, and what it reports back. */
export interface VideoPlayerPort {
  /** Every change the player reports. */
  readonly changes: Subscribable<VideoPlayback>;
  /** Where the video is now, in seconds. */
  currentSeconds(): Promise<number>;
  play(): Promise<void>;
  pause(): Promise<void>;
  seekTo(seconds: number): Promise<void>;
  setRate(rate: number): Promise<void>;
  /** Cues another video in the same player (playlist next / previous). */
  loadVideo(videoId: string): Promise<void>;
  /** The player itself, to put on screen. */
  view(props: VideoPlayerViewProps): ReactNode;
  close(): Promise<void>;
}

/**
 * Makes the player for one video. `captionLanguage` is a preference only:
 * YouTube's own menu still offers every subtitle track the video has.
 * `autoPlay` starts playback immediately (e.g. when advancing in a playlist)
 * instead of only cueing the video.
 */
export type VideoPlayerFactory = (
  videoId: string,
  options: {
    readonly captionLanguage: string;
    readonly autoPlay?: boolean | undefined;
  },
) => VideoPlayerPort;
