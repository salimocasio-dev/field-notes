import { type ReactElement, useState } from "react";
import { CourseText, type CourseLanguage, NocheIcon, typeClass } from "@coqui/ui";
import type { LibraryVideoCard, LibraryVideoShelfData } from "../video-shelf.ts";
import { LibraryWording } from "../wording.ts";
import { ShelfPlank } from "./LibraryPieces.tsx";
import { ShelfScroller } from "./LibraryShelves.tsx";
import "./library.css";

const forwardChevron = {
  viewBox: 24,
  strokeWidth: 2.4,
  matchTextDirection: true,
  shapes: [{ d: "M9 5l7 7-7 7", fill: false, stroke: true }],
} as const;

const playlistMark = {
  viewBox: 24,
  matchTextDirection: false,
  strokeWidth: 2,
  shapes: [
    { d: "M4 7h11M4 12h11M4 17h7", fill: false, stroke: true },
    { d: "M17 14v6l4-3z", fill: true, stroke: false },
  ],
} as const;

function VideoShelfCard({
  card,
  course,
  onOpen,
}: {
  readonly card: LibraryVideoCard;
  readonly course: CourseLanguage;
  readonly onOpen: () => void;
}): ReactElement {
  const isVideo = card.kind === "video";
  const showPlaylistCount = !isVideo && card.videoCount !== null && card.videoCount > 0;
  const duration = isVideo
    ? LibraryWording.videoDurationBadge({
        durationSeconds: card.durationSeconds,
        totalMinutes: card.effectiveTotalMinutes,
      })
    : "";
  const progress = card.progressFraction;
  const thumb = card.thumbnailUrl;
  // A missing or failed thumbnail is Flutter's `_VideoThumbnailFallback`, never the broken-image glyph.
  const [thumbFailed, setThumbFailed] = useState(false);
  const showThumb = thumb !== null && thumb !== "" && !thumbFailed;
  const meta = isVideo
    ? LibraryWording.videoMeta({
        watchedMinutes: card.effectiveWatchedMinutes,
        totalMinutes: card.effectiveTotalMinutes,
      })
    : card.suggested
      ? LibraryWording.suggestedPlaylistMeta({ cefrLevel: card.cefrLevel, accent: card.accent })
      : LibraryWording.savedPlaylistMeta({
          watchedCount: card.watchedCount,
          videoCount: card.videoCount,
        });
  const fallbackTitle = isVideo
    ? LibraryWording.savedVideoFallbackTitle
    : LibraryWording.savedPlaylistFallbackTitle;
  const title = card.hasTitle ? card.title.trim() : fallbackTitle;
  return (
    <button
      type="button"
      className="library-video-card"
      data-testid={`library-video:${card.id}`}
      aria-label={`${title}, ${meta}`}
      onClick={onOpen}
    >
      <span className="library-video-thumb" role="img" aria-label={LibraryWording.videoThumbnailSemantic}>
        {showThumb ? (
          <img
            className="library-video-image"
            data-testid={`library-video-thumb:${card.id}`}
            src={thumb}
            alt=""
            loading="lazy"
            width={213}
            height={120}
            onError={() => {
              setThumbFailed(true);
            }}
          />
        ) : (
          <span
            className="library-video-fallback"
            data-testid={`library-video-thumb-fallback:${card.id}`}
            data-overlay={showPlaylistCount ? "true" : "false"}
          >
            {isVideo ? null : (
              <span className="library-video-play library-video-play--inline">
                <NocheIcon icon="play" size={16} />
              </span>
            )}
          </span>
        )}
        {isVideo ? (
          <span className="library-video-play" data-testid={`library-video-play-mark:${card.id}`}>
            <NocheIcon icon="play" size={16} />
          </span>
        ) : null}
        {isVideo && duration !== "" ? (
          <span
            className={`library-video-duration ${typeClass("label")}`}
            data-testid={`library-video-duration:${card.id}`}
          >
            {duration}
          </span>
        ) : null}
        {isVideo && progress !== null && progress > 0 ? (
          <span className="library-video-progress" data-testid={`library-video-progress:${card.id}`}>
            <span className="library-video-progress-fill" style={{ width: `${String(progress * 100)}%` }} />
          </span>
        ) : null}
        {showPlaylistCount ? (
          <span className="library-video-count" data-testid={`library-video-playlist-count:${card.id}`}>
            <span className={typeClass("rowTitle")}>{String(card.videoCount)}</span>
            <NocheIcon icon={playlistMark} size={20} />
          </span>
        ) : null}
      </span>
      {card.hasTitle ? (
        <CourseText course={course} type="button" as="span" className="library-video-title">
          {title}
        </CourseText>
      ) : (
        <span className={`library-video-title ${typeClass("button")}`}>{title}</span>
      )}
      <span className={`library-video-meta ${typeClass("label")}`}>{meta}</span>
    </button>
  );
}

/** `LibraryVideosShelf`: a label row with "All videos ›", then 213 wide cards on a plank. */
export function LibraryVideosShelf({
  videos,
  course,
  onOpenVideos,
  onOpenVideo,
}: {
  readonly videos: LibraryVideoShelfData | null;
  readonly course: CourseLanguage;
  readonly onOpenVideos: () => void;
  readonly onOpenVideo: (card: LibraryVideoCard) => void;
}): ReactElement {
  const cards = videos?.visibleCards ?? [];
  const hasSaved = videos?.hasSaved ?? false;
  return (
    <section className="library-shelf" data-testid="library-videos-shelf" data-top="8" aria-label={LibraryWording.videosSection}>
      <div className="library-videos-head">
        <h2 className={`library-section-label-text ${typeClass("label")}`}>{LibraryWording.videosSection}</h2>
        <button
          type="button"
          className="library-videos-all"
          data-testid="library-videos-entry"
          onClick={onOpenVideos}
        >
          <span className={typeClass("buttonStrong")}>{LibraryWording.allVideos}</span>
          <NocheIcon icon={forwardChevron} size={16} />
        </button>
      </div>
      {cards.length === 0 ? (
        <p className={`library-shelf-empty ${typeClass("body")}`}>{LibraryWording.videosEmptyNoSuggestions}</p>
      ) : (
        <>
          {hasSaved ? null : (
            <p className={`library-shelf-prompt ${typeClass("body")}`}>{LibraryWording.videosEmptyPrompt}</p>
          )}
          <div className="library-shelf-stack">
            <div className="library-shelf-plank-at-top" aria-hidden="true">
              <ShelfPlank />
            </div>
            <ShelfScroller height={132} align="start" grow testId="library-videos-scroll">
              {cards.map((card) => (
                <VideoShelfCard
                  key={card.id}
                  card={card}
                  course={course}
                  onOpen={() => {
                    onOpenVideo(card);
                  }}
                />
              ))}
            </ShelfScroller>
          </div>
        </>
      )}
    </section>
  );
}
