import { NocheIcon, a11yLabel, typeClass } from '@coqui/ui';
import { VIDEO_WORDING } from '../wording.ts';
import { VideoBackButton } from './VideoBackButton.tsx';
import { OutlinePill } from './TranscriptChrome.tsx';
import './video-styles.css';

export interface VideoScreenHeaderProps {
  readonly backLabel: string;
  readonly onBack: () => void;
}

export function VideoScreenHeader({ backLabel, onBack }: VideoScreenHeaderProps) {
  return (
    <header className="coqui-video-header">
      <VideoBackButton wrapTestId="video-back-wrap" label={backLabel} onPress={onBack} />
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
    <div className="coqui-video-controls-wrap">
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
          <span className={`coqui-video-rate ${typeClass('bodyLarge')}`}>{VIDEO_WORDING.rate(rate)}</span>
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
    <div className="coqui-video-failed-wrap">
      <div data-testid="video-player-failed" className="coqui-video-failed">
        <div className={`${typeClass('body')} coqui-video-text`}>
          {VIDEO_WORDING.playerLoadFailed}
        </div>
        <div className="coqui-video-failed-actions">
          <OutlinePill
            testId="video-retry"
            ariaLabel={VIDEO_WORDING.tryAgain}
            label={VIDEO_WORDING.tryAgain}
            icon="sentenceAgain"
            onPress={onRetry}
          />
          <OutlinePill
            testId="video-open-youtube"
            ariaLabel={VIDEO_WORDING.openInYouTube}
            label={VIDEO_WORDING.openInYouTube}
            trailingIcon="externalLink"
            onPress={onOpenInYouTube}
          />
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
