import { typeClass } from '@coqui/ui';
import { useLayoutEffect, useRef, useState, type Ref } from 'react';
import './video-styles.css';

export interface VideoFieldProps {
  readonly label: string;
  readonly placeholder: string;
  readonly value: string;
  readonly onChange: (value: string) => void;
  readonly testId: string;
  /** `page` fills with the panel colour, `lesson` with the lesson panel. */
  readonly tone?: 'page' | 'lesson';
  /** A box of 4 to 8 lines that grows with its text. */
  readonly multiline?: boolean;
  readonly type?: 'text' | 'url';
  readonly dir?: 'ltr' | undefined;
  readonly onEnter?: (() => void) | undefined;
  readonly inputRef?: Ref<HTMLInputElement> | undefined;
}

/**
 * A filled field with a floating label, as the Flutter `InputDecoration` draws it: the label sits
 * in the field while it is empty and unfocused, and floats onto the top border once it has focus
 * or text. The hint shows only while the field is focused and empty.
 */
export function VideoField({
  label,
  placeholder,
  value,
  onChange,
  testId,
  tone = 'page',
  multiline = false,
  type = 'text',
  dir,
  onEnter,
  inputRef,
}: VideoFieldProps) {
  const [focused, setFocused] = useState(false);
  const areaRef = useRef<HTMLTextAreaElement | null>(null);
  const floating = focused || value !== '';

  useLayoutEffect(() => {
    const area = areaRef.current;
    if (area === null) return;
    area.style.blockSize = 'auto';
    area.style.blockSize = `${String(area.scrollHeight + 2)}px`;
  }, [value, multiline]);

  const shared = {
    'data-testid': testId,
    placeholder,
    value,
    onFocus: () => {
      setFocused(true);
    },
    onBlur: () => {
      setFocused(false);
    },
  };

  return (
    <label className="coqui-video-field" data-floating={floating ? 'true' : 'false'} data-tone={tone}>
      <span className={`coqui-video-field-label ${typeClass(floating ? 'label' : 'body')}`}>
        {label}
      </span>
      {multiline ? (
        <textarea
          {...shared}
          ref={areaRef}
          rows={4}
          spellCheck={false}
          autoCorrect="off"
          autoCapitalize="none"
          autoComplete="off"
          className={`coqui-video-field-control ${typeClass('body')}`}
          onChange={(event) => {
            onChange(event.target.value);
          }}
        />
      ) : (
        <input
          {...shared}
          ref={inputRef}
          type={type}
          dir={dir}
          spellCheck={false}
          autoCorrect="off"
          autoCapitalize="none"
          autoComplete="off"
          enterKeyHint="go"
          className={`coqui-video-field-control ${typeClass('body')}`}
          onChange={(event) => {
            onChange(event.target.value);
          }}
          onKeyDown={(event) => {
            if (event.key === 'Enter' && onEnter !== undefined) {
              event.preventDefault();
              onEnter();
            }
          }}
        />
      )}
    </label>
  );
}
