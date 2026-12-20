import { NocheIcon, typeClass } from '@coqui/ui';
import type { Playlist } from '../playlists/playlist-registry.ts';
import { VIDEO_WORDING } from '../wording.ts';
import { YouTubeThumbnail } from './YouTubeThumbnail.tsx';
import './video-styles.css';

export interface VideoInfoSectionProps {
  readonly title: string;
  readonly author: string;
  readonly totalMinutes: number | null;
}

export function VideoInfoSection({ title, author, totalMinutes }: VideoInfoSectionProps) {
  const cleanTitle = title.trim();
  const cleanAuthor = author.trim();
  const metaParts = [
    ...(cleanAuthor !== '' ? [cleanAuthor] : []),
    ...(totalMinutes !== null ? [`${String(totalMinutes)} min`] : []),
  ];
  if (cleanTitle === '' && metaParts.length === 0) {
    return null;
  }
  const bylineParts = metaParts.length > 0 ? [...metaParts, VIDEO_WORDING.onYouTube] : [];
  return (
    <section data-testid="video-info" className="coqui-video-info">
      {cleanTitle !== '' && (
        <div className={`coqui-video-info-title ${typeClass('row')} coqui-video-text`}>
          {cleanTitle}
        </div>
      )}
      {bylineParts.length > 0 && (
        <div className={`${typeClass('bodySmall')} coqui-video-label`}>
          {bylineParts.join(' · ')}
        </div>
      )}
    </section>
  );
}

export interface VideoQueueSectionProps {
  readonly playlist: Playlist;
  readonly currentIndex: number;
  readonly queueOpen: boolean;
  readonly onToggleQueue: () => void;
  readonly onSelectIndex: (index: number) => void;
}

/** Previous / Next and a collapsible "Up next" list, below the transcript. */
export function VideoQueueSection({
  playlist,
  currentIndex,
  queueOpen,
  onToggleQueue,
  onSelectIndex,
}: VideoQueueSectionProps) {
  const last = playlist.items.length - 1;
  const hasPrev = currentIndex > 0;
  const hasNext = currentIndex >= 0 && currentIndex < last;

  return (
    <section data-testid="video-queue" className="coqui-video-queue">
      <div className="coqui-video-queue-nav">
        <button
          type="button"
          data-testid="video-prev"
          disabled={!hasPrev}
          aria-label={VIDEO_WORDING.previous}
          className={`noche-pressable coqui-video-queue-btn ${typeClass('body')}`}
          onClick={() => {
            if (hasPrev) onSelectIndex(currentIndex - 1);
          }}
        >
          {VIDEO_WORDING.previous}
        </button>
        <button
          type="button"
          data-testid="video-next"
          disabled={!hasNext}
          aria-label={VIDEO_WORDING.next}
          className={`noche-pressable coqui-video-queue-btn ${typeClass('body')}`}
          onClick={() => {
            if (hasNext) onSelectIndex(currentIndex + 1);
          }}
        >
          {VIDEO_WORDING.next}
        </button>
      </div>

      <button
        type="button"
        data-testid="video-queue-toggle"
        aria-expanded={queueOpen}
        aria-label={queueOpen ? VIDEO_WORDING.hideQueue : VIDEO_WORDING.showQueue}
        className="noche-pressable coqui-video-queue-toggle"
        onClick={onToggleQueue}
      >
        <span className={`coqui-video-queue-toggle-text ${typeClass('body')}`}>
          {`${VIDEO_WORDING.upNext} · ${playlist.title} · ${VIDEO_WORDING.position(
            currentIndex,
            playlist.items.length,
          )}`}
        </span>
        <NocheIcon icon={queueOpen ? 'chevronUp' : 'chevronDown'} size={20} />
      </button>

      {queueOpen &&
        playlist.items.map((item, idx) => {
          const isCurrent = idx === currentIndex;
          return (
            <button
              key={item.videoId}
              type="button"
              data-testid={`video-queue-item-${String(idx)}`}
              data-current={isCurrent ? 'true' : 'false'}
              aria-current={isCurrent ? 'true' : undefined}
              aria-label={item.title}
              className="noche-pressable coqui-video-queue-item"
              onClick={() => {
                onSelectIndex(idx);
              }}
            >
              <span
                data-current={isCurrent ? 'true' : 'false'}
                className={`coqui-video-queue-num ${typeClass('bodySmall')}`}
              >
                {String(idx + 1)}
              </span>
              <YouTubeThumbnail
                videoId={item.videoId}
                width={64}
                height={36}
                borderRadius={6}
                testId={`video-queue-thumb-${item.videoId}`}
              />
              <span className="coqui-video-row-text">
                <span
                  className={`coqui-video-queue-item-title coqui-video-row-title ${typeClass('body')}`}
                >
                  {item.title}
                </span>
                <span className={`${typeClass('bodySmall')} coqui-video-label`}>
                  {`${String(item.minutes)} min`}
                </span>
              </span>
            </button>
          );
        })}
    </section>
  );
}

export const YOUTUBE_TERMS_URL = 'https://www.youtube.com/t/terms';
export const GOOGLE_PRIVACY_URL = 'https://policies.google.com/privacy';

export interface VideoLegalFooterProps {
  readonly testId?: string | undefined;
}

export function VideoLegalFooter({ testId }: VideoLegalFooterProps) {
  return (
    <footer data-testid={testId} className="coqui-video-legal">
      <a
        href={YOUTUBE_TERMS_URL}
        target="_blank"
        rel="noopener noreferrer"
        className={`coqui-video-legal-link ${typeClass('bodySmall')}`}
      >
        {VIDEO_WORDING.youTubeTerms}
      </a>
      <a
        href={GOOGLE_PRIVACY_URL}
        target="_blank"
        rel="noopener noreferrer"
        className={`coqui-video-legal-link ${typeClass('bodySmall')}`}
      >
        {VIDEO_WORDING.googlePrivacy}
      </a>
    </footer>
  );
}
