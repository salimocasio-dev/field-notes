import { NocheNextButton, typeClass } from '@coqui/ui';
import { useRef } from 'react';
import { VIDEO_WORDING } from '../wording.ts';
import './video-styles.css';

export interface TranscriptEditorProps {
  readonly value: string;
  readonly note: string | null;
  readonly canLoadFile: boolean;
  readonly onChange: (value: string) => void;
  readonly onLoadServiceFile?: (() => void) | undefined;
  readonly onSelectBrowserFile?: ((file: File) => void) | undefined;
  readonly onCancel: () => void;
  readonly onSave: () => void;
}

export function TranscriptEditor({
  value,
  note,
  canLoadFile,
  onChange,
  onLoadServiceFile,
  onSelectBrowserFile,
  onCancel,
  onSave,
}: TranscriptEditorProps) {
  const fileInputRef = useRef<HTMLInputElement | null>(null);

  const handleLoadClick = (): void => {
    if (onLoadServiceFile !== undefined && canLoadFile) {
      onLoadServiceFile();
      return;
    }
    fileInputRef.current?.click();
  };

  return (
    <div className="coqui-video-stack">
      <label className="coqui-video-input-label">
        <span className={`${typeClass('label')} coqui-video-label`}>
          {VIDEO_WORDING.subtitlesLabel}
        </span>
        <textarea
          data-testid="transcript-text"
          rows={5}
          spellCheck={false}
          autoCorrect="off"
          className={`${typeClass('body')} coqui-video-textarea`}
          placeholder={VIDEO_WORDING.subtitlesHint}
          value={value}
          onChange={(event) => {
            onChange(event.target.value);
          }}
        />
      </label>

      {note !== null && (
        <div
          role="status"
          aria-live="polite"
          data-testid="transcript-editor-note"
          className={`${typeClass('bodySmall')} coqui-video-label`}
        >
          {note}
        </div>
      )}

      <div className="coqui-video-row-actions">
        {(canLoadFile || onSelectBrowserFile !== undefined) && (
          <>
            <input
              ref={fileInputRef}
              type="file"
              accept=".srt,.vtt"
              data-testid="transcript-file-input"
              hidden
              onChange={(event) => {
                const file = event.target.files?.[0];
                if (file !== undefined) onSelectBrowserFile?.(file);
                event.target.value = '';
              }}
            />
            <button
              type="button"
              data-testid="transcript-file"
              className={`noche-pressable coqui-video-outline-pill ${typeClass('button')}`}
              onClick={handleLoadClick}
            >
              {VIDEO_WORDING.loadFile}
            </button>
          </>
        )}

        <button
          type="button"
          data-testid="transcript-cancel"
          className={`noche-pressable coqui-video-link-btn ${typeClass('button')}`}
          onClick={onCancel}
        >
          {VIDEO_WORDING.cancel}
        </button>
      </div>

      <div data-testid="transcript-save-wrap">
        <NocheNextButton
          label={VIDEO_WORDING.addSubtitles}
          onPress={onSave}
          ariaLabel={VIDEO_WORDING.addSubtitles}
        />
      </div>
    </div>
  );
}
