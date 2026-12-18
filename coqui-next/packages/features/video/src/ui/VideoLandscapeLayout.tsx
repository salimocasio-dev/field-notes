import { NocheIcon, typeClass, useNextAction, type NocheIconData } from '@coqui/ui';
import type { ReactNode } from 'react';
import type { Playlist } from '../playlists/playlist-registry.ts';
import { WordKeeper } from '../transcripts/keep-word.ts';
import type {
  TranscriptController,
  TranscriptOpenCard,
} from '../transcripts/transcript-controller.ts';
import { VIDEO_WORDING } from '../wording.ts';
import { MIN_PLAYER_SIDE } from './player-size.ts';
import { RemoveSubtitlesSheet } from './RemoveSubtitlesSheet.tsx';
import { AddHereRow, OutlinePill, TranscriptLoadingDots } from './TranscriptChrome.tsx';
import { VideoBackButton } from './VideoBackButton.tsx';
import { formatCueTime } from './TranscriptCueList.tsx';
import { TranscriptEditor } from './TranscriptEditor.tsx';
import { TranscriptWordCard } from './TranscriptWordCard.tsx';
import './video-styles.css';

export { MIN_PLAYER_SIDE };

export interface VideoSidewaysMetrics {
  readonly playerWidth: number;
  readonly playerHeight: number;
}

function clamp(value: number, min: number, max: number): number {
  return Math.min(Math.max(value, min), max);
}

/**
 * Computes the 16:9 player size when the viewport is a sideways phone
 * (`maxWidth > maxHeight && maxHeight <= 600`) with room for a >= 64px
 * subtitle strip below the player and a >= 240px side column.
 * Returns null for upright or tablet viewports.
 */
export function computeSidewaysMetrics(
  maxWidth: number,
  maxHeight: number,
): VideoSidewaysMetrics | null {
  if (maxWidth <= maxHeight || maxHeight > 600) return null;
  const minStripHeight = 64;
  const minPanelWidth = 240;
  const maxPlayerHeight = maxHeight - minStripHeight;
  const maxPlayerWidth = maxWidth - minPanelWidth;
  if (maxPlayerHeight < MIN_PLAYER_SIDE || maxPlayerWidth < MIN_PLAYER_SIDE) {
    return null;
  }
  const candidateHeight = Math.min(maxPlayerHeight, (maxPlayerWidth * 9) / 16);
  if (candidateHeight < MIN_PLAYER_SIDE) return null;
  const playerWidth = clamp(
    Math.round((candidateHeight * 16) / 9),
    MIN_PLAYER_SIDE,
    maxPlayerWidth,
  );
  const playerHeight = clamp(
    Math.round((playerWidth * 9) / 16),
    MIN_PLAYER_SIDE,
    maxPlayerHeight,
  );
  if (playerWidth < MIN_PLAYER_SIDE || playerHeight < MIN_PLAYER_SIDE) {
    return null;
  }
  return { playerWidth, playerHeight };
}

export interface VideoLandscapeStripProps {
  readonly transcript: TranscriptController;
  readonly onSelectWord: (card: TranscriptOpenCard) => void;
  readonly onReplayLine: (seconds: number) => void;
  readonly onGenerate: () => void;
}

export function VideoLandscapeStrip({
  transcript,
  onSelectWord,
  onReplayLine,
  onGenerate,
}: VideoLandscapeStripProps) {
  const cues = transcript.cues;
  const displayIdx = transcript.displayCueIndex;
  const activeCue = displayIdx >= 0 ? cues[displayIdx] : undefined;
  const card = transcript.card;
  const startEditing = (): void => {
    transcript.startEditing();
  };

  return (
    <div data-testid="video-landscape-strip" className="coqui-video-landscape-strip">
      {activeCue !== undefined ? (
        <div className="coqui-video-strip-line">
          <button
            type="button"
            data-testid="video-landscape-line-time"
            aria-label={VIDEO_WORDING.playLineAgain}
            className={`noche-pressable coqui-video-strip-time ${typeClass('bodySmall')}`}
            onClick={() => {
              onReplayLine(activeCue.startMs / 1000);
            }}
          >
            {formatCueTime(activeCue.startMs)}
          </button>
          <div className="coqui-video-strip-words">
            {activeCue.text
              .split(/\s+/)
              .filter((w) => w !== '')
              .map((written, wordIndex, words) => {
                if (transcript.lookup.keyOf(written) === '') {
                  return (
                    <span
                      key={`${String(wordIndex)}-${written}`}
                      className={`coqui-video-strip-word ${typeClass('row')} coqui-video-text`}
                    >
                      {written}
                    </span>
                  );
                }
                const info = transcript.lookup.infoFor(written);
                const selected =
                  card?.lineIndex === displayIdx && card.wordIndex === wordIndex;
                return (
                  <button
                    key={`${String(wordIndex)}-${written}`}
                    type="button"
                    data-testid={`transcript-word-${String(displayIdx)}-${String(wordIndex)}`}
                    data-selected={selected ? 'true' : 'false'}
                    aria-label={VIDEO_WORDING.wordLabel(info.word)}
                    className={`coqui-video-word-btn coqui-video-strip-word ${typeClass('row')}`}
                    onClick={() => {
                      onSelectWord({
                        info,
                        line: activeCue.text,
                        opensSentence: WordKeeper.opensSentence(words, wordIndex),
                        lineIndex: displayIdx,
                        wordIndex,
                      });
                    }}
                  >
                    {written}
                  </button>
                );
              })}
          </div>
        </div>
      ) : transcript.autoState === 'loading' ? (
        <div
          role="status"
          aria-live="polite"
          data-testid="transcript-generate-loading"
          className="coqui-video-loading"
        >
          <TranscriptLoadingDots />
          <span className={`${typeClass('body')} coqui-video-text`}>
            {VIDEO_WORDING.generatingSubtitles}
          </span>
        </div>
      ) : transcript.autoState === 'failed' ? (
        <div className="coqui-video-strip-notice">
          <span
            data-testid="transcript-generate-error"
            className={`coqui-video-strip-message ${typeClass('bodySmall')} coqui-video-text`}
          >
            {VIDEO_WORDING.generateFailed}
          </span>
          {transcript.canGenerate && (
            <OutlinePill
              testId="transcript-generate-retry"
              label={VIDEO_WORDING.tryAgain}
              icon="sentenceAgain"
              onPress={onGenerate}
            />
          )}
          <AddHereRow compact onStartEditing={startEditing} />
        </div>
      ) : transcript.autoState === 'capReached' ? (
        <div className="coqui-video-strip-notice">
          <span
            data-testid="transcript-generate-cap"
            className={`coqui-video-strip-message ${typeClass('bodySmall')} coqui-video-text`}
          >
            {VIDEO_WORDING.generateCapReached}
          </span>
          <AddHereRow compact onStartEditing={startEditing} />
        </div>
      ) : cues.length === 0 ? (
        <div className="coqui-video-strip-notice">
          <span data-testid="transcript-empty" className={`${typeClass('body')} coqui-video-text`}>
            {VIDEO_WORDING.noTranscript}
          </span>
          {transcript.canGenerate && (
            <OutlinePill
              testId="transcript-generate"
              label={VIDEO_WORDING.generateSubtitles}
              onPress={onGenerate}
            />
          )}
          <AddHereRow compact onStartEditing={startEditing} />
        </div>
      ) : null}
    </div>
  );
}

export interface VideoLandscapeSidePanelProps {
  readonly transcript: TranscriptController;
  readonly playing: boolean;
  readonly failed: boolean;
  readonly rate: number;
  readonly loop: boolean;
  readonly videoSaved: boolean;
  readonly title: string;
  readonly author: string;
  readonly totalMinutes: number | null;
  readonly playlist: Playlist | null;
  readonly currentIndex: number;
  readonly backSemanticLabel: string;
  readonly saveFeedback: string | null;
  readonly confirmingRemove: boolean;
  readonly onBack: () => void;
  readonly onOpenInYouTube: () => void;
  readonly onPlayOrPause: () => void;
  readonly onBack5: () => void;
  readonly onNextSpeed: () => void;
  readonly onToggleLoop: () => void;
  readonly onToggleSaveVideo: () => void;
  readonly onRetry: () => void;
  readonly onSelectIndex: (index: number) => void;
  readonly onCloseCard: () => void;
  readonly onRequestRemoveSubtitles: () => void;
  readonly onConfirmRemoveSubtitles: () => void;
  readonly onCancelRemoveSubtitles: () => void;
}

/** The forward chevron of the sideways Next button (Flutter `forwardChevronIcon`). */
const FORWARD_CHEVRON_ICON: NocheIconData = {
  shapes: [{ d: 'M9 5l7 7-7 7', fill: false, stroke: true }],
  strokeWidth: 2.6,
  viewBox: 24,
  matchTextDirection: true,
};

interface SidewaysPlayButtonProps {
  readonly playing: boolean;
  readonly onPress: () => void;
}

/** The play or pause pill: this screen's one orange action. */
function SidewaysPlayButton({ playing, onPress }: SidewaysPlayButtonProps) {
  const granted = useNextAction(true, 'VideoLandscape Play');
  const label = playing ? VIDEO_WORDING.pause : VIDEO_WORDING.play;
  return (
    <div data-testid="video-play-wrap" className="coqui-video-landscape-play">
      <button
        type="button"
        data-look={granted ? 'next' : 'quiet'}
        className={`noche-pressable coqui-video-next-fill coqui-video-play-pill ${typeClass('rowTitle')}`}
        onClick={onPress}
      >
        <NocheIcon icon={playing ? 'pause' : 'videoPlay'} size={20} />
        <span className="coqui-video-ellipsis">{label}</span>
      </button>
    </div>
  );
}

interface SidewaysQueueButtonProps {
  readonly label: string;
  readonly testId: string;
  readonly enabled: boolean;
  readonly onPress: () => void;
  readonly leadingIcon?: 'back' | undefined;
  readonly trailingIcon?: NocheIconData | undefined;
}

function SidewaysQueueButton({
  label,
  testId,
  enabled,
  onPress,
  leadingIcon,
  trailingIcon,
}: SidewaysQueueButtonProps) {
  return (
    <button
      type="button"
      data-testid={testId}
      disabled={!enabled}
      className={`noche-pressable coqui-video-sideways-queue-btn ${typeClass('button')}`}
      onClick={onPress}
    >
      {leadingIcon !== undefined && <NocheIcon icon={leadingIcon} size={16} />}
      <span className="coqui-video-ellipsis">{label}</span>
      {trailingIcon !== undefined && <NocheIcon icon={trailingIcon} size={16} />}
    </button>
  );
}

export function VideoLandscapeSidePanel(props: VideoLandscapeSidePanelProps) {
  const {
    transcript,
    playing,
    failed,
    rate,
    loop,
    videoSaved,
    title,
    author,
    totalMinutes,
    playlist,
    currentIndex,
    backSemanticLabel,
    saveFeedback,
    confirmingRemove,
  } = props;

  const cues = transcript.cues;
  const card = transcript.card;

  const metaParts =
    playlist !== null && currentIndex >= 0
      ? [
          VIDEO_WORDING.position(currentIndex, playlist.items.length),
          ...(author !== '' ? [author] : []),
        ]
      : [
          ...(author !== '' ? [author] : []),
          ...(totalMinutes !== null ? [`${String(totalMinutes)} min`] : []),
        ];
  const meta = metaParts.join(' · ');

  return (
    <>
      <div className="coqui-video-landscape-topbar">
        <VideoBackButton
          wrapTestId="video-back-wrap"
          label={backSemanticLabel}
          onPress={props.onBack}
        />
        <button
          type="button"
          data-testid="video-open-youtube"
          aria-label={VIDEO_WORDING.openInYouTube}
          className={`noche-pressable coqui-video-youtube-link ${typeClass('button')}`}
          onClick={props.onOpenInYouTube}
        >
          <span className="coqui-video-ellipsis">{VIDEO_WORDING.onYouTube}</span>
          <NocheIcon icon="externalLink" size={16} />
        </button>
      </div>

      <div className="coqui-video-landscape-body">
        {confirmingRemove ? (
          <RemoveSubtitlesSheet
            inline
            onConfirm={props.onConfirmRemoveSubtitles}
            onCancel={props.onCancelRemoveSubtitles}
          />
        ) : transcript.editing ? (
          <TranscriptEditor
            value={transcript.editorText}
            note={transcript.editorNote}
            canLoadFile={transcript.canLoadFile}
            onChange={(text) => {
              transcript.setEditorText(text);
            }}
            onLoadServiceFile={() => {
              void transcript.loadFile();
            }}
            onSelectBrowserFile={(file) => {
              void transcript.loadBrowserFile(file);
            }}
            onCancel={() => {
              transcript.cancelEditing();
            }}
            onSave={() => {
              void transcript.commit(transcript.editorText);
            }}
          />
        ) : (
          <>
            {card !== null ? (
              <TranscriptWordCard
                word={card.info.word}
                meaning={card.info.meaning}
                keepState={transcript.keeper.stateOf(card.info.word)}
                canKeep={transcript.keeper.canKeep}
                askingMeaning={transcript.askingMeaning}
                meaningMissing={transcript.meaningMissing}
                meaningText={transcript.meaningText}
                onClose={props.onCloseCard}
                onKeep={() => transcript.keepWord()}
                onMeaningChange={(text) => {
                  transcript.setMeaningText(text);
                }}
              />
            ) : (
              <>
                {title !== '' && (
                  <div className={`coqui-video-side-title ${typeClass('rowTitle')} coqui-video-text`}>
                    {title}
                  </div>
                )}
                {meta !== '' && (
                  <div
                    className={`coqui-video-side-meta ${typeClass('bodySmall')} coqui-video-label`}
                  >
                    {meta}
                  </div>
                )}
                {failed && (
                  <div data-testid="video-player-failed" className="coqui-video-side-failed">
                    <div className={`${typeClass('bodySmall')} coqui-video-text`}>
                      {VIDEO_WORDING.playerLoadFailed}
                    </div>
                    <OutlinePill
                      testId="video-retry"
                      label={VIDEO_WORDING.tryAgain}
                      icon="sentenceAgain"
                      expand
                      onPress={props.onRetry}
                    />
                  </div>
                )}
                {saveFeedback !== null && (
                  <div
                    role="status"
                    aria-live="polite"
                    data-testid="video-save-status"
                    className={`coqui-video-side-feedback ${typeClass('bodySmall')} coqui-video-label`}
                  >
                    {saveFeedback}
                  </div>
                )}
                {transcript.userRaw !== null && cues.length > 0 && (
                  <div className="coqui-video-side-links">
                    <button
                      type="button"
                      data-testid="transcript-add"
                      data-compact="true"
                      className={`noche-pressable coqui-video-link-btn ${typeClass('bodySmall')}`}
                      onClick={() => {
                        transcript.startEditing();
                      }}
                    >
                      {VIDEO_WORDING.replaceSubtitles}
                    </button>
                    <button
                      type="button"
                      data-testid="transcript-remove"
                      data-compact="true"
                      className={`noche-pressable coqui-video-link-btn ${typeClass('bodySmall')}`}
                      onClick={props.onRequestRemoveSubtitles}
                    >
                      {VIDEO_WORDING.removeSubtitles}
                    </button>
                  </div>
                )}
              </>
            )}

            <div className="coqui-video-landscape-spacer" />
            <SidewaysPlayButton playing={playing} onPress={props.onPlayOrPause} />

            {card === null && (
              <>
                <div
                  role="group"
                  aria-label={VIDEO_WORDING.playback}
                  data-testid="video-controls"
                  className="coqui-video-controls-bar coqui-video-controls-bar--sideways"
                >
                  <button
                    type="button"
                    data-testid="video-back5"
                    aria-label={VIDEO_WORDING.back5}
                    className="noche-pressable coqui-video-control-btn"
                    onClick={props.onBack5}
                  >
                    <NocheIcon icon="sentenceAgain" size={22} />
                    <span className={`${typeClass('tabLabel')} coqui-video-ellipsis`}>
                      {VIDEO_WORDING.back5}
                    </span>
                  </button>
                  <button
                    type="button"
                    data-testid="video-speed"
                    aria-label={VIDEO_WORDING.speedNow(rate)}
                    className="noche-pressable coqui-video-control-btn"
                    onClick={props.onNextSpeed}
                  >
                    <span className={`${typeClass('rowTitle')} coqui-video-ellipsis`}>
                      {VIDEO_WORDING.rate(rate)}
                    </span>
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
                    onClick={props.onToggleLoop}
                  >
                    <NocheIcon icon="loop" size={22} />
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
                    onClick={props.onToggleSaveVideo}
                  >
                    <NocheIcon icon="bookmark" size={20} />
                    <span className={`${typeClass('tabLabel')} coqui-video-ellipsis`}>
                      {videoSaved ? VIDEO_WORDING.savedLabel : VIDEO_WORDING.save}
                    </span>
                  </button>
                </div>

                {playlist !== null && (
                  <div className="coqui-video-sideways-queue">
                    <SidewaysQueueButton
                      testId="video-prev"
                      label={VIDEO_WORDING.previous}
                      leadingIcon="back"
                      enabled={currentIndex > 0}
                      onPress={() => {
                        props.onSelectIndex(currentIndex - 1);
                      }}
                    />
                    <SidewaysQueueButton
                      testId="video-next"
                      label={VIDEO_WORDING.next}
                      trailingIcon={FORWARD_CHEVRON_ICON}
                      enabled={currentIndex >= 0 && currentIndex < playlist.items.length - 1}
                      onPress={() => {
                        props.onSelectIndex(currentIndex + 1);
                      }}
                    />
                  </div>
                )}
              </>
            )}
          </>
        )}
      </div>
    </>
  );
}

export interface VideoLandscapeLayoutProps extends VideoLandscapeSidePanelProps {
  readonly metrics: VideoSidewaysMetrics;
  readonly playerBox: ReactNode;
  readonly onSelectWord: (card: TranscriptOpenCard) => void;
  readonly onReplayLine: (seconds: number) => void;
  readonly onGenerate: () => void;
}

export function VideoLandscapeLayout(props: VideoLandscapeLayoutProps) {
  const { metrics, playerBox, transcript, onSelectWord, onReplayLine, onGenerate } = props;

  return (
    <div data-testid="video-landscape" className="coqui-video-landscape">
      <div
        className="coqui-video-landscape-main"
        style={{ width: `${String(metrics.playerWidth)}px` }}
      >
        {playerBox}
        <VideoLandscapeStrip
          transcript={transcript}
          onSelectWord={onSelectWord}
          onReplayLine={onReplayLine}
          onGenerate={onGenerate}
        />
      </div>

      <aside data-testid="video-landscape-panel" className="coqui-video-landscape-panel">
        <VideoLandscapeSidePanel {...props} />
      </aside>
    </div>
  );
}
