// video_shelf.dart: the Videos shelf a screen outside the videos feature shows.
// Value equality, `hashCode` and `toString` of the Dart classes are not ported.
import type { Subscribable } from './subscribable';

// video_shelf.dart: VideoShelfKind
export const VIDEO_SHELF_KINDS = ['video', 'playlist'] as const;
/** What one Videos shelf card stands for. */
export type VideoShelfKind = (typeof VIDEO_SHELF_KINDS)[number];

// video_shelf.dart: VideoShelfCard
/**
 * One card on the Videos shelf. Plain data: the screen that draws it builds the thumbnail
 * address, the route and the progress bar from these fields. The Dart constructor
 * defaults (`title` empty, the optional fields null, `suggested` false) are the caller's
 * to write here.
 */
export interface VideoShelfCard {
  /** The saved item's id: the YouTube video id of a video, the playlist's id for a playlist. */
  readonly id: string;
  readonly kind: VideoShelfKind;
  /** The title as saved, or empty when it is not known (the screen supplies a fallback). */
  readonly title: string;
  /** The YouTube video id whose picture the card shows, or null for none. */
  readonly thumbnailVideoId: string | null;
  /** The YouTube video id the card opens (for a playlist, the one to play next), or null. */
  readonly openVideoId: string | null;
  /** The playlist the card belongs to or opens, or null for a lone video. */
  readonly playlistId: string | null;
  /** A video's length and how much of it was watched, in seconds. */
  readonly durationSeconds?: number | null | undefined;
  readonly watchedSeconds?: number | null | undefined;
  /** A playlist's length and how much of it was watched, in minutes. */
  readonly totalMinutes?: number | null | undefined;
  readonly watchedMinutes?: number | null | undefined;
  /** How many videos a playlist has and how many of them were watched. */
  readonly videoCount?: number | null | undefined;
  readonly watchedCount?: number | null | undefined;
  /** The level the item is meant for (`A1`, `A2`...), or null. */
  readonly cefrLevel?: string | null | undefined;
  /** The speakers' accent label, or null. */
  readonly accent?: string | null | undefined;
  /** True for a playlist suggested for the learner's level, false for a saved item. */
  readonly suggested: boolean;
}

// video_shelf.dart: VideoShelfData
/** What the Videos shelf shows now. */
export interface VideoShelfData {
  /** The cards in shelf order. Callers never change the list. */
  readonly cards: readonly VideoShelfCard[];
  /** True when `cards` are the learner's saved items, false when they are suggestions. */
  readonly hasSaved: boolean;
}

// video_shelf.dart: VideoShelfData.empty
/** Nothing saved and nothing suggested. Frozen. */
export const EMPTY_VIDEO_SHELF_DATA: VideoShelfData = Object.freeze({
  cards: Object.freeze([]),
  hasSaved: false,
});

// video_shelf.dart: VideoShelfSource
/**
 * Read-only view of the learner's videos for screens outside the videos feature. The
 * videos feature implements it; nobody else reads its storage.
 */
export interface VideoShelfSource {
  /** The shelf now. Never throws: `EMPTY_VIDEO_SHELF_DATA` when there is nothing to show. */
  readonly shelf: VideoShelfData;
  /**
   * Fires after the saved videos, the watch progress or the playlists change; listeners
   * read `shelf` again. Never errors.
   */
  readonly changes: Subscribable<void>;
}
