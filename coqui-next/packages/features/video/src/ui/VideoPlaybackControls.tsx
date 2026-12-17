import { NocheIcon, NocheIconButton, a11yLabel, typeClass } from '@coqui/ui';
import { VIDEO_WORDING } from '../wording.ts';
import './video-styles.css';

export interface VideoScreenHeaderProps {
  readonly backLabel: string;
  readonly onBack: () => void;
}

export function VideoScreenHeader({ backLabel, onBack }: VideoScreenHeaderProps) {
  return (
    <header className="coqui-video-header">
      <div data-testid="video-back-wrap">
        <NocheIconButton icon="back" label={backLabel} onPress={onBack} />
      </div>
    </header>
  );
}

export interface VideoPlaybackControlsProps {
  readonly rate: number;
  readonly loop: boolean;
  readonly videoSaved: boolean;
  readonly onBack5: () => void;
  readonly onNextSpeed: () => void;
  readonly onToggleLoop: () => void;
  readonly onToggleSaveVideo: () => void;
}

export function VideoPlaybackControls({
  rate,
  loop,
  videoSaved,
  onBack5,
  onNextSpeed,
  onToggleLoop,
  onToggleSaveVideo,
}: VideoPlaybackControlsProps) {
  return (
    <div className="coqui-video-section">
      <div
        role="group"
        aria-label={VIDEO_WORDING.playback}
        data-testid="video-controls"
        className="coqui-video-controls-bar"
      >
        <button
          type="button"
          data-testid="video-back5"
          aria-label={VIDEO_WORDING.back5}
          className="noche-pressable coqui-video-control-btn"
          onClick={onBack5}
        >
          <NocheIcon icon="sentenceAgain" size={24} />
          <span className={`${typeClass('tabLabel')} coqui-video-ellipsis`}>
            {VIDEO_WORDING.back5}
          </span>
        </button>

        <button
          type="button"
          data-testid="video-speed"
          aria-label={VIDEO_WORDING.speedNow(rate)}
          className="noche-pressable coqui-video-control-btn"
          onClick={onNextSpeed}
        >
          <span className={typeClass('bodyLarge')}>{VIDEO_WORDING.rate(rate)}</span>
          <span className={`${typeClass('tabLabel')} coqui-video-ellipsis`}>
            {VIDEO_WORDING.speed}
          </span>
        </button>

        <button
          type="button"
          data-testid="video-loop"
          aria-label={VIDEO_WORDING.loop}
          aria-pressed={loop}
          data-active={loop ? 'true' : 'false'}
          className="noche-pressable coqui-video-control-btn"
          onClick={onToggleLoop}
        >
          <NocheIcon icon="loop" size={24} />
          <span className={`${typeClass('tabLabel')} coqui-video-ellipsis`}>
            {VIDEO_WORDING.loop}
          </span>
        </button>

        <button
          type="button"
          data-testid="video-save"
          aria-label={videoSaved ? VIDEO_WORDING.savedLabel : VIDEO_WORDING.save}
          aria-pressed={videoSaved}
          data-active={videoSaved ? 'true' : 'false'}
          className="noche-pressable coqui-video-control-btn"
          onClick={onToggleSaveVideo}
        >
          <NocheIcon icon="bookmark" size={24} />
          <span className={`${typeClass('tabLabel')} coqui-video-ellipsis`}>
            {videoSaved ? VIDEO_WORDING.savedLabel : VIDEO_WORDING.save}
          </span>
        </button>
      </div>
    </div>
  );
}

export interface VideoPlayerFailedBannerProps {
  readonly onRetry: () => void;
  readonly onOpenInYouTube: () => void;
}

/** Recovery card shown below the player (never over it) when loading fails. */
export function VideoPlayerFailedBanner({
  onRetry,
  onOpenInYouTube,
}: VideoPlayerFailedBannerProps) {
  return (
    <div className="coqui-video-section">
      <div data-testid="video-player-failed" className="coqui-video-lesson-card">
        <div className={`${typeClass('body')} coqui-video-text`}>
          {VIDEO_WORDING.playerLoadFailed}
        </div>
        <div className="coqui-video-row-split">
          <button
            type="button"
            data-testid="video-retry"
            aria-label={VIDEO_WORDING.tryAgain}
            className={`noche-pressable coqui-video-outline-pill ${typeClass('button')}`}
            onClick={onRetry}
          >
            <NocheIcon icon="sentenceAgain" size={18} />
            <span>{VIDEO_WORDING.tryAgain}</span>
          </button>
          <button
            type="button"
            data-testid="video-open-youtube"
            aria-label={VIDEO_WORDING.openInYouTube}
            className={`noche-pressable coqui-video-outline-pill ${typeClass('button')}`}
            onClick={onOpenInYouTube}
          >
            <span>{VIDEO_WORDING.openInYouTube}</span>
            <NocheIcon icon="externalLink" size={16} />
          </button>
        </div>
      </div>
    </div>
  );
}

export function resolveVideoBackLabel(
  hasPlaylist: boolean,
  a11yWords?: Readonly<Record<string, string>>,
): string {
  if (hasPlaylist) return VIDEO_WORDING.backToPlaylist;
  return a11yLabel('back', a11yWords === undefined ? undefined : { courseWords: a11yWords });
}
