import { NocheIcon, typeClass, useNextAction } from '@coqui/ui';
import { useRef } from 'react';
import { VIDEO_WORDING } from '../wording.ts';
import { OutlinePill, TRANSCRIPT_FILE_ICON, TRANSCRIPT_INFO_ICON } from './TranscriptChrome.tsx';
import { VideoField } from './VideoField.tsx';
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
  const saveGranted = useNextAction(true, 'TranscriptEditor Add subtitles');

  const handleLoadClick = (): void => {
    if (onLoadServiceFile !== undefined && canLoadFile) {
      onLoadServiceFile();
      return;
    }
    fileInputRef.current?.click();
  };

  return (
    <div className="coqui-video-editor">
      <VideoField
        multiline
        tone="lesson"
        testId="transcript-text"
        label={VIDEO_WORDING.subtitlesLabel}
        placeholder={VIDEO_WORDING.subtitlesHint}
        value={value}
        onChange={onChange}
      />

      {note !== null && (
        <div
          role="status"
          aria-live="polite"
          data-testid="transcript-editor-note"
          className="coqui-video-editor-note"
        >
          <NocheIcon icon={TRANSCRIPT_INFO_ICON} size={20} className="coqui-video-label" />
          <span className={`${typeClass('bodySmall')} coqui-video-label`}>{note}</span>
        </div>
      )}

      <div className="coqui-video-editor-actions">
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
            <OutlinePill
              testId="transcript-file"
              tone="lesson"
              label={VIDEO_WORDING.loadFile}
              icon={TRANSCRIPT_FILE_ICON}
              onPress={handleLoadClick}
            />
          </>
        )}

        <button
          type="button"
          data-testid="transcript-cancel"
          className={`noche-pressable coqui-video-cancel-link ${typeClass('button')}`}
          onClick={onCancel}
        >
          {VIDEO_WORDING.cancel}
        </button>

        <button
          type="button"
          data-testid="transcript-save"
          data-look={saveGranted ? 'next' : 'quiet'}
          aria-label={VIDEO_WORDING.addSubtitles}
          className={`noche-pressable coqui-video-next-fill coqui-video-save-pill ${typeClass('buttonStrong')}`}
          onClick={onSave}
        >
          {VIDEO_WORDING.addSubtitles}
        </button>
      </div>
    </div>
  );
}
