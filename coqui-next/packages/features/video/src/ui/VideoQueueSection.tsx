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
  const bylineParts = [
    ...(author !== '' ? [author] : []),
    ...(totalMinutes !== null ? [`${String(totalMinutes)} min`] : []),
    VIDEO_WORDING.onYouTube,
  ];
  return (
    <section className="coqui-video-section coqui-video-stack-xs">
      {title !== '' && (
        <div className={`${typeClass('row')} coqui-video-text`}>{title}</div>
      )}
      <div className={`${typeClass('bodySmall')} coqui-video-label`}>
        {bylineParts.join(' · ')}
      </div>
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
    <section data-testid="video-queue" className="coqui-video-section coqui-video-stack-sm">
      <div className="coqui-video-row-split">
        <button
          type="button"
          data-testid="video-prev"
          disabled={!hasPrev}
          aria-label={VIDEO_WORDING.previous}
          className={`noche-pressable coqui-video-outline-pill ${typeClass('buttonStrong')}`}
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
          className={`noche-pressable coqui-video-outline-pill ${typeClass('buttonStrong')}`}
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
        className="noche-pressable coqui-video-header"
        onClick={onToggleQueue}
      >
        <span className={`${typeClass('body')} coqui-video-text`}>
          {`${VIDEO_WORDING.upNext} · ${playlist.title} · ${VIDEO_WORDING.position(
            currentIndex,
            playlist.items.length,
          )}`}
        </span>
        <NocheIcon icon={queueOpen ? 'chevronUp' : 'chevronDown'} size={20} />
      </button>

      {queueOpen && (
        <div className="coqui-video-stack-xs">
          {playlist.items.map((item, idx) => {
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
                  className={`coqui-video-index-num ${typeClass('bodySmall')}`}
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
                <span className="coqui-video-suggestion-body">
                  <span className={`${typeClass('body')} coqui-video-queue-item-title`}>
                    {item.title}
                  </span>
                  <span className={`${typeClass('bodySmall')} coqui-video-label`}>
                    {`${String(item.minutes)} min`}
                  </span>
                </span>
              </button>
            );
          })}
        </div>
      )}
    </section>
  );
}

export function VideoLegalFooter({ testId }: { readonly testId?: string | undefined }) {
  return (
    <footer data-testid={testId} className="coqui-video-legal">
      <div className={typeClass('bodySmall')}>{VIDEO_WORDING.youTubeTerms}</div>
      <div className={typeClass('bodySmall')}>{VIDEO_WORDING.googlePrivacy}</div>
    </footer>
  );
}
