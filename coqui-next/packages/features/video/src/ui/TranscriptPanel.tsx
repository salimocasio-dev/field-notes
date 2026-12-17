import { typeClass } from '@coqui/ui';
import { useEffect, useState } from 'react';
import type { TranscriptController } from '../transcripts/transcript-controller.ts';
import { VIDEO_WORDING } from '../wording.ts';
import { RemoveSubtitlesSheet } from './RemoveSubtitlesSheet.tsx';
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
      className="coqui-video-section coqui-video-stack-sm"
    >
      <h2 className={`${typeClass('label')} coqui-video-label`}>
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
            <div className="coqui-video-stack">
              <div className="coqui-video-row-split">
                <button
                  type="button"
                  data-testid="transcript-add"
                  data-expand="true"
                  className={`noche-pressable coqui-video-outline-pill ${typeClass('button')}`}
                  onClick={() => {
                    controller.startEditing();
                  }}
                >
                  {VIDEO_WORDING.replaceSubtitles}
                </button>
                <button
                  type="button"
                  data-testid="transcript-remove"
                  data-expand="true"
                  className={`noche-pressable coqui-video-outline-pill ${typeClass('button')}`}
                  onClick={() => {
                    void controller.requestRemove(confirmRemove);
                  }}
                >
                  {VIDEO_WORDING.removeSubtitles}
                </button>
              </div>
              {confirmRemove === undefined && controller.confirmingRemove && (
                <RemoveSubtitlesSheet
                  onConfirm={() => {
                    void controller.remove();
                  }}
                  onCancel={() => {
                    controller.cancelConfirmRemove();
                  }}
                />
              )}
            </div>
          )}
        </>
      ) : auto === 'loading' ? (
        <div
          role="status"
          aria-live="polite"
          data-testid="transcript-generate-loading"
          className="coqui-video-row-actions"
        >
          <span aria-hidden="true" className="coqui-video-loading-dots">
            <span className="coqui-video-loading-dot" />
            <span className="coqui-video-loading-dot" />
            <span className="coqui-video-loading-dot" />
          </span>
          <span className={`${typeClass('body')} coqui-video-text`}>
            {VIDEO_WORDING.generatingSubtitles}
          </span>
        </div>
      ) : auto === 'failed' ? (
        <div className="coqui-video-stack-sm">
          <div
            role="status"
            aria-live="polite"
            data-testid="transcript-generate-error"
            className={`${typeClass('body')} coqui-video-text`}
          >
            {VIDEO_WORDING.generateFailed}
          </div>
          {canGenerate && (
            <div>
              <button
                type="button"
                data-testid="transcript-generate-retry"
                className={`noche-pressable coqui-video-outline-pill ${typeClass('button')}`}
                onClick={() => {
                  void controller.generate();
                }}
              >
                {VIDEO_WORDING.tryAgain}
              </button>
            </div>
          )}
          <AddHereRow onStartEditing={() => { controller.startEditing(); }} />
        </div>
      ) : auto === 'capReached' ? (
        <div className="coqui-video-stack-sm">
          <div
            role="status"
            aria-live="polite"
            data-testid="transcript-generate-cap"
            className={`${typeClass('body')} coqui-video-text`}
          >
            {VIDEO_WORDING.generateCapReached}
          </div>
          <button
            type="button"
            disabled
            data-testid="transcript-generate-cap-button"
            data-expand="true"
            className={`noche-pressable coqui-video-outline-pill ${typeClass('button')}`}
          >
            {VIDEO_WORDING.generateSubtitles}
          </button>
          <AddHereRow onStartEditing={() => { controller.startEditing(); }} />
        </div>
      ) : (
        <div className="coqui-video-stack-sm">
          <div data-testid="transcript-empty" className={`${typeClass('body')} coqui-video-text`}>
            {VIDEO_WORDING.noTranscript}
          </div>
          {canGenerate && (
            <button
              type="button"
              data-testid="transcript-generate"
              data-expand="true"
              className={`noche-pressable coqui-video-outline-pill ${typeClass('button')}`}
              onClick={() => {
                void controller.generate();
              }}
            >
              {VIDEO_WORDING.generateSubtitles}
            </button>
          )}
          <AddHereRow onStartEditing={() => { controller.startEditing(); }} />
        </div>
      )}
    </section>
  );
}

function AddHereRow({ onStartEditing }: { readonly onStartEditing: () => void }) {
  return (
    <div className="coqui-video-row-actions">
      <span className={`${typeClass('bodySmall')} coqui-video-label`}>
        {VIDEO_WORDING.haveYourOwn}
      </span>
      <button
        type="button"
        data-testid="transcript-add"
        aria-label={VIDEO_WORDING.addHere}
        className={`noche-pressable coqui-video-link-btn ${typeClass('bodySmall')}`}
        onClick={onStartEditing}
      >
        {VIDEO_WORDING.addHere}
      </button>
    </div>
  );
}
