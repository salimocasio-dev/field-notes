import { typeClass } from '@coqui/ui';
import { useEffect, useState } from 'react';
import type { TranscriptController } from '../transcripts/transcript-controller.ts';
import { VIDEO_WORDING } from '../wording.ts';
import { RemoveSubtitlesSheet } from './RemoveSubtitlesSheet.tsx';
import { AddHereRow, OutlinePill, TranscriptLoadingDots, TranscriptStatusRow } from './TranscriptChrome.tsx';
import { TranscriptCueList } from './TranscriptCueList.tsx';
import { TranscriptEditor } from './TranscriptEditor.tsx';
import { TranscriptWordCard } from './TranscriptWordCard.tsx';
import './video-styles.css';

export interface TranscriptPanelProps {
  readonly controller: TranscriptController;
  readonly onSeek: (seconds: number) => void;
  readonly confirmRemove?: (() => Promise<boolean>) | undefined;
  readonly onCloseCard?: (() => void) | undefined;
}

export function TranscriptPanel({
  controller,
  onSeek,
  confirmRemove,
  onCloseCard,
}: TranscriptPanelProps) {
  const [, setTick] = useState(0);

  useEffect(() => {
    return controller.changes.subscribe(() => {
      setTick((prev) => prev + 1);
    });
  }, [controller]);

  const cues = controller.cues;
  const card = controller.card;
  const auto = controller.autoState;
  const canGenerate = controller.canGenerate;

  return (
    <section
      aria-label={VIDEO_WORDING.transcript}
      data-testid="transcript-panel"
      className="coqui-video-transcript"
    >
      <h2 className={`coqui-video-transcript-title ${typeClass('label')} coqui-video-label`}>
        {VIDEO_WORDING.transcript}
      </h2>

      {controller.editing ? (
        <TranscriptEditor
          value={controller.editorText}
          note={controller.editorNote}
          canLoadFile={controller.canLoadFile}
          onChange={(text) => {
            controller.setEditorText(text);
          }}
          onLoadServiceFile={() => {
            void controller.loadFile();
          }}
          onSelectBrowserFile={(file) => {
            void controller.loadBrowserFile(file);
          }}
          onCancel={() => {
            controller.cancelEditing();
          }}
          onSave={() => {
            void controller.commit(controller.editorText);
          }}
        />
      ) : cues.length > 0 ? (
        <>
          <TranscriptCueList
            cues={cues}
            currentIndex={controller.currentIndex}
            lookup={controller.lookup}
            selectedLineIndex={card?.lineIndex ?? null}
            selectedWordIndex={card?.wordIndex ?? null}
            onSeek={onSeek}
            onSelectWord={(selected) => {
              controller.showCard(selected);
            }}
          />

          {card !== null && (
            <TranscriptWordCard
              word={card.info.word}
              meaning={card.info.meaning}
              keepState={controller.keeper.stateOf(card.info.word)}
              canKeep={controller.keeper.canKeep}
              askingMeaning={controller.askingMeaning}
              meaningMissing={controller.meaningMissing}
              meaningText={controller.meaningText}
              onClose={onCloseCard ?? (() => { controller.closeCard(); })}
              onKeep={() => {
                controller.keepWord();
              }}
              onMeaningChange={(text) => {
                controller.setMeaningText(text);
              }}
            />
          )}

          {controller.userRaw !== null && (
            <>
              <div className="coqui-video-track-actions">
                <OutlinePill
                  testId="transcript-add"
                  tone="lesson"
                  expand
                  label={VIDEO_WORDING.replaceSubtitles}
                  onPress={() => {
                    controller.startEditing();
                  }}
                />
                <OutlinePill
                  testId="transcript-remove"
                  tone="lesson"
                  expand
                  label={VIDEO_WORDING.removeSubtitles}
                  onPress={() => {
                    void controller.requestRemove(confirmRemove);
                  }}
                />
              </div>
              {confirmRemove === undefined && controller.confirmingRemove && (
                <div className="coqui-video-inline-remove">
                  <RemoveSubtitlesSheet
                    inline
                    onConfirm={() => {
                      void controller.remove();
                    }}
                    onCancel={() => {
                      controller.cancelConfirmRemove();
                    }}
                  />
                </div>
              )}
            </>
          )}
        </>
      ) : auto === 'loading' ? (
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
      ) : auto === 'failed' ? (
        <>
          <TranscriptStatusRow testId="transcript-generate-error">
            {VIDEO_WORDING.generateFailed}
          </TranscriptStatusRow>
          {canGenerate && (
            <div className="coqui-video-transcript-pill coqui-video-transcript-pill--start">
              <OutlinePill
                testId="transcript-generate-retry"
                label={VIDEO_WORDING.tryAgain}
                icon="sentenceAgain"
                onPress={() => {
                  void controller.generate();
                }}
              />
            </div>
          )}
          <AddHereRow
            onStartEditing={() => {
              controller.startEditing();
            }}
          />
        </>
      ) : auto === 'capReached' ? (
        <>
          <TranscriptStatusRow testId="transcript-generate-cap">
            {VIDEO_WORDING.generateCapReached}
          </TranscriptStatusRow>
          <div className="coqui-video-transcript-pill">
            <OutlinePill
              testId="transcript-generate-cap-button"
              expand
              label={VIDEO_WORDING.generateSubtitles}
            />
          </div>
          <AddHereRow
            onStartEditing={() => {
              controller.startEditing();
            }}
          />
        </>
      ) : (
        <>
          <div data-testid="transcript-empty" className={`${typeClass('body')} coqui-video-text`}>
            {VIDEO_WORDING.noTranscript}
          </div>
          {canGenerate && (
            <div className="coqui-video-transcript-pill">
              <OutlinePill
                testId="transcript-generate"
                expand
                label={VIDEO_WORDING.generateSubtitles}
                onPress={() => {
                  void controller.generate();
                }}
              />
            </div>
          )}
          <AddHereRow
            onStartEditing={() => {
              controller.startEditing();
            }}
          />
        </>
      )}
    </section>
  );
}
