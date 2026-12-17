import { NocheIcon, NocheIconButton, NocheNextButton, typeClass } from '@coqui/ui';
import type { ReactNode } from 'react';
import type { Playlist } from '../playlists/playlist-registry.ts';
import { WordKeeper } from '../transcripts/keep-word.ts';
import type {
  TranscriptController,
  TranscriptOpenCard,
} from '../transcripts/transcript-controller.ts';
import { VIDEO_WORDING } from '../wording.ts';
import { RemoveSubtitlesSheet } from './RemoveSubtitlesSheet.tsx';
import { formatCueTime } from './TranscriptCueList.tsx';
import { TranscriptEditor } from './TranscriptEditor.tsx';
import { TranscriptWordCard } from './TranscriptWordCard.tsx';
import './video-styles.css';

export const MIN_PLAYER_SIDE = 200;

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

  return (
    <div data-testid="video-landscape-strip" className="coqui-video-landscape-strip">
      {activeCue !== undefined ? (
        <>
          <button
            type="button"
            data-testid="video-landscape-line-time"
            aria-label={VIDEO_WORDING.playLineAgain}
            className={`noche-pressable coqui-video-accent-listening ${typeClass('bodySmall')}`}
            onClick={() => {
              onReplayLine(activeCue.startMs / 1000);
            }}
          >
            {formatCueTime(activeCue.startMs)}
          </button>
          <div className="coqui-video-cue-words">
            {activeCue.text
              .split(/\s+/)
              .filter((w) => w !== '')
              .map((written, wordIndex, words) => {
                if (transcript.lookup.keyOf(written) === '') {
                  return (
                    <span
                      key={`${String(wordIndex)}-${written}`}
                      className={`${typeClass('row')} coqui-video-text`}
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
                    className={`coqui-video-word-btn ${typeClass('row')}`}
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
        </>
      ) : transcript.autoState === 'loading' ? (
        <div role="status" aria-live="polite" data-testid="transcript-generate-loading">
          <span className={`${typeClass('body')} coqui-video-text`}>
            {VIDEO_WORDING.generatingSubtitles}
          </span>
        </div>
      ) : transcript.autoState === 'failed' ? (
        <div className="coqui-video-row-actions">
          <span data-testid="transcript-generate-error" className={typeClass('bodySmall')}>
            {VIDEO_WORDING.generateFailed}
          </span>
          {transcript.canGenerate && (
            <button
              type="button"
              data-testid="transcript-generate-retry"
              className={`noche-pressable coqui-video-outline-pill ${typeClass('button')}`}
              onClick={onGenerate}
            >
              {VIDEO_WORDING.tryAgain}
            </button>
          )}
          <button
            type="button"
            data-testid="transcript-add"
            className={`noche-pressable coqui-video-link-btn ${typeClass('bodySmall')}`}
            onClick={() => { transcript.startEditing(); }}
          >
            {VIDEO_WORDING.addHere}
          </button>
        </div>
      ) : transcript.autoState === 'capReached' ? (
        <div className="coqui-video-row-actions">
          <span data-testid="transcript-generate-cap" className={typeClass('bodySmall')}>
            {VIDEO_WORDING.generateCapReached}
          </span>
          <button
            type="button"
            data-testid="transcript-add"
            className={`noche-pressable coqui-video-link-btn ${typeClass('bodySmall')}`}
            onClick={() => { transcript.startEditing(); }}
          >
            {VIDEO_WORDING.addHere}
          </button>
        </div>
      ) : cues.length === 0 ? (
        <div className="coqui-video-row-actions">
          <span data-testid="transcript-empty" className={typeClass('body')}>
            {VIDEO_WORDING.noTranscript}
          </span>
          {transcript.canGenerate && (
            <button
              type="button"
              data-testid="transcript-generate"
              className={`noche-pressable coqui-video-outline-pill ${typeClass('button')}`}
              onClick={onGenerate}
            >
              {VIDEO_WORDING.generateSubtitles}
            </button>
          )}
          <button
            type="button"
            data-testid="transcript-add"
            className={`noche-pressable coqui-video-link-btn ${typeClass('bodySmall')}`}
            onClick={() => { transcript.startEditing(); }}
          >
            {VIDEO_WORDING.addHere}
          </button>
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
        <div data-testid="video-back-wrap">
          <NocheIconButton icon="back" label={backSemanticLabel} onPress={props.onBack} />
        </div>
        <button
          type="button"
          data-testid="video-open-youtube"
          aria-label={VIDEO_WORDING.openInYouTube}
          className={`noche-pressable coqui-video-link-btn ${typeClass('button')}`}
          onClick={props.onOpenInYouTube}
        >
          <span>{VIDEO_WORDING.onYouTube}</span>
        </button>
      </div>

      {confirmingRemove ? (
        <RemoveSubtitlesSheet
          onConfirm={props.onConfirmRemoveSubtitles}
          onCancel={props.onCancelRemoveSubtitles}
        />
      ) : transcript.editing ? (
        <TranscriptEditor
          value={transcript.editorText}
          note={transcript.editorNote}
          canLoadFile={transcript.canLoadFile}
          onChange={(text) => { transcript.setEditorText(text); }}
          onLoadServiceFile={() => {
            void transcript.loadFile();
          }}
          onSelectBrowserFile={(file) => {
            void transcript.loadBrowserFile(file);
          }}
          onCancel={() => { transcript.cancelEditing(); }}
          onSave={() => {
            void transcript.commit(transcript.editorText);
          }}
        />
      ) : (
        <div className="coqui-video-stack">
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
              onMeaningChange={(text) => { transcript.setMeaningText(text); }}
            />
          ) : (
            <div className="coqui-video-stack-xs">
              {title !== '' && (
                <div className={`${typeClass('rowTitle')} coqui-video-text`}>{title}</div>
              )}
              {meta !== '' && (
                <div className={`${typeClass('bodySmall')} coqui-video-label`}>{meta}</div>
              )}
              {failed && (
                <div data-testid="video-player-failed" className="coqui-video-lesson-card">
                  <div className={`${typeClass('bodySmall')} coqui-video-text`}>
                    {VIDEO_WORDING.playerLoadFailed}
                  </div>
                  <button
                    type="button"
                    data-testid="video-retry"
                    className={`noche-pressable coqui-video-outline-pill ${typeClass('button')}`}
                    onClick={props.onRetry}
                  >
                    <NocheIcon icon="sentenceAgain" size={18} />
                    <span>{VIDEO_WORDING.tryAgain}</span>
                  </button>
                </div>
              )}
              {saveFeedback !== null && (
                <div
                  role="status"
                  aria-live="polite"
                  data-testid="video-save-status"
                  className={`${typeClass('bodySmall')} coqui-video-label`}
                >
                  {saveFeedback}
                </div>
              )}
              {transcript.userRaw !== null && cues.length > 0 && (
                <div className="coqui-video-row-actions">
                  <button
                    type="button"
                    data-testid="transcript-add"
                    className={`noche-pressable coqui-video-link-btn ${typeClass('bodySmall')}`}
                    onClick={() => { transcript.startEditing(); }}
                  >
                    {VIDEO_WORDING.replaceSubtitles}
                  </button>
                  <button
                    type="button"
                    data-testid="transcript-remove"
                    className={`noche-pressable coqui-video-link-btn ${typeClass('bodySmall')}`}
                    onClick={props.onRequestRemoveSubtitles}
                  >
                    {VIDEO_WORDING.removeSubtitles}
                  </button>
                </div>
              )}
            </div>
          )}

          <div className="coqui-video-stack-sm">
            <div data-testid="video-play-wrap">
              <NocheNextButton
                label={playing ? VIDEO_WORDING.pause : VIDEO_WORDING.play}
                onPress={props.onPlayOrPause}
              />
            </div>

            {card === null && (
              <>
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
                    onClick={props.onBack5}
                  >
                    <NocheIcon icon="sentenceAgain" size={22} />
                    <span className={typeClass('tabLabel')}>{VIDEO_WORDING.back5}</span>
                  </button>
                  <button
                    type="button"
                    data-testid="video-speed"
                    aria-label={VIDEO_WORDING.speedNow(rate)}
                    className="noche-pressable coqui-video-control-btn"
                    onClick={props.onNextSpeed}
                  >
                    <span className={typeClass('rowTitle')}>{VIDEO_WORDING.rate(rate)}</span>
                    <span className={typeClass('tabLabel')}>{VIDEO_WORDING.speed}</span>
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
                    <span className={typeClass('tabLabel')}>{VIDEO_WORDING.loop}</span>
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
                    <span className={typeClass('tabLabel')}>
                      {videoSaved ? VIDEO_WORDING.savedLabel : VIDEO_WORDING.save}
                    </span>
                  </button>
                </div>

                {playlist !== null && (
                  <div className="coqui-video-row-split">
                    <button
                      type="button"
                      data-testid="video-prev"
                      disabled={currentIndex <= 0}
                      className={`noche-pressable coqui-video-outline-pill ${typeClass('button')}`}
                      onClick={() => { props.onSelectIndex(currentIndex - 1); }}
                    >
                      {VIDEO_WORDING.previous}
                    </button>
                    <button
                      type="button"
                      data-testid="video-next"
                      disabled={currentIndex < 0 || currentIndex >= playlist.items.length - 1}
                      className={`noche-pressable coqui-video-outline-pill ${typeClass('button')}`}
                      onClick={() => { props.onSelectIndex(currentIndex + 1); }}
                    >
                      {VIDEO_WORDING.next}
                    </button>
                  </div>
                )}
              </>
            )}
          </div>
        </div>
      )}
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
