import type { AppRoute } from "@coqui/contracts";
import {
  type VideoShelfCard,
  type VideoShelfData,
  type VideoShelfKind,
  isYouTubeVideoId,
} from "./contracts.ts";

export { isYouTubeVideoId };

export function youTubeThumbnailUrl(videoId: string | null | undefined): string | null {
  return videoId !== undefined && videoId !== null && isYouTubeVideoId(videoId)
    ? `https://i.ytimg.com/vi/${videoId}/mqdefault.jpg`
    : null;
}

export type LibraryVideoKind = VideoShelfKind;

export class LibraryVideoCard {
  readonly id: string;
  readonly kind: LibraryVideoKind;
  readonly title: string;
  readonly thumbnailVideoId: string | null;
  readonly openVideoId: string | null;
  readonly playlistId: string | null;
  readonly durationSeconds: number | null;
  readonly watchedSeconds: number | null;
  readonly totalMinutes: number | null;
  readonly watchedMinutes: number | null;
  readonly videoCount: number | null;
  readonly watchedCount: number | null;
  readonly cefrLevel: string | null;
  readonly accent: string | null;
  readonly suggested: boolean;

  constructor(input: VideoShelfCard) {
    this.id = input.id;
    this.kind = input.kind;
    this.title = input.title ?? "";
    this.thumbnailVideoId = input.thumbnailVideoId ?? null;
    this.openVideoId = input.openVideoId ?? null;
    this.playlistId = input.playlistId ?? null;
    this.durationSeconds = input.durationSeconds ?? null;
    this.watchedSeconds = input.watchedSeconds ?? null;
    this.totalMinutes = input.totalMinutes ?? null;
    this.watchedMinutes = input.watchedMinutes ?? null;
    this.videoCount = input.videoCount ?? null;
    this.watchedCount = input.watchedCount ?? null;
    this.cefrLevel = input.cefrLevel ?? null;
    this.accent = input.accent ?? null;
    this.suggested = input.suggested ?? false;
  }

  static fromContract(card: VideoShelfCard): LibraryVideoCard {
    return new LibraryVideoCard(card);
  }

  get hasTitle(): boolean {
    return this.title.trim().length > 0;
  }

  get isEmptyPlaylist(): boolean {
    if (this.kind !== "playlist") return false;
    if (this.videoCount !== null) return this.videoCount <= 0;
    return this.openVideoId === null || !isYouTubeVideoId(this.openVideoId);
  }

  get thumbnailUrl(): string | null {
    return youTubeThumbnailUrl(this.thumbnailVideoId);
  }

  get effectiveTotalMinutes(): number | null {
    if (this.totalMinutes !== null && this.totalMinutes > 0) return this.totalMinutes;
    if (this.durationSeconds !== null && this.durationSeconds > 0) {
      return Math.max(1, Math.min(1_000_000, Math.round(this.durationSeconds / 60)));
    }
    return null;
  }

  get effectiveWatchedMinutes(): number | null {
    if (this.watchedMinutes !== null && this.watchedMinutes > 0) return this.watchedMinutes;
    if (this.watchedSeconds !== null && this.watchedSeconds > 0) {
      const cap = this.effectiveTotalMinutes ?? 1_000_000;
      return Math.max(1, Math.min(cap, Math.round(this.watchedSeconds / 60)));
    }
    return null;
  }

  get progressFraction(): number | null {
    if (this.kind !== "video") return null;
    if (
      this.durationSeconds !== null &&
      this.durationSeconds > 0 &&
      this.watchedSeconds !== null &&
      this.watchedSeconds > 0
    ) {
      return Math.max(0.0, Math.min(1.0, this.watchedSeconds / this.durationSeconds));
    }
    const total = this.effectiveTotalMinutes;
    const watched = this.effectiveWatchedMinutes;
    if (total !== null && total > 0 && watched !== null && watched > 0) {
      return Math.max(0.0, Math.min(1.0, watched / total));
    }
    return null;
  }

  get route(): AppRoute {
    if (this.openVideoId !== null && isYouTubeVideoId(this.openVideoId)) {
      return {
        type: "videoRoute",
        videoId: this.openVideoId,
        playlistId: this.kind === "playlist" ? (this.playlistId ?? this.id) : this.playlistId,
      };
    }
    return { type: "videosRoute" };
  }
}

export class LibraryVideoShelfData {
  static readonly empty = new LibraryVideoShelfData([], false);

  constructor(
    readonly cards: readonly LibraryVideoCard[],
    readonly hasSaved: boolean,
  ) {}

  static fromContract(data: VideoShelfData): LibraryVideoShelfData {
    const filtered: LibraryVideoCard[] = [];
    for (const raw of data.cards) {
      const card = LibraryVideoCard.fromContract(raw);
      if (!card.isEmptyPlaylist) filtered.push(card);
    }
    if (filtered.length === 0 && !data.hasSaved) {
      return LibraryVideoShelfData.empty;
    }
    return new LibraryVideoShelfData(Object.freeze(filtered), data.hasSaved);
  }

  get visibleCards(): readonly LibraryVideoCard[] {
    return this.cards.filter((card) => !card.isEmptyPlaylist);
  }
}
