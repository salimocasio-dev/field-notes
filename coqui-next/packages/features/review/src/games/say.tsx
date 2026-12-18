import { CourseText, NocheIcon, NocheMic, typeClass } from '@coqui/ui';
import { courseOf } from '../course';
import type { SayItem } from '../items';
import { heardLine, wording } from '../wording';
import { LitSentence } from './lit';
import type { GameProps } from './types';
import './say.css';

/**
 * Dilo: the word to say in a pill, the sentence with the word bold and underlined, the mic, a fixed line of
 * status ("Listening…", "Try again") and a fixed line of what was heard.
 */
export function SayGame({ item, language, round, session }: GameProps & { readonly item: SayItem }) {
  const course = courseOf(language);
  const ready = round.phase === 'answering';
  const state = round.phase === 'prompt' || round.phase === 'opening' ? 'theySpeak' :
    round.phase === 'listening' ? 'listening' : round.phase === 'thinking' ? 'thinking' :
      round.speechResult ?? 'ready';
  const level = round.phase === 'listening' || (state === 'theySpeak' && round.playing) ? 0.6 : 0;
  const status = round.phase === 'listening' ? wording.listening : round.speechResult === 'notYet' && ready ? wording.tryAgain : '';
  const right = round.speechResult === 'right';
  const heard = round.speechResult === null ? null : round.transcript;
  return (
    <div className="rv-say">
      <div className="rv-card rv-say-card" data-hidden={round.phase === 'opening' || undefined}>
        <div className="rv-say-word">
          <span className={`rv-say-label ${typeClass('body')}`}>{wording.sayTargetWord}</span>
          <CourseText course={course} className="rv-say-pill" type="rowTitle">{item.word}</CourseText>
        </div>
        {!item.wordAlone && <LitSentence language={language} text={item.text} word={item.word} type="transcriptNow" underline />}
      </div>
      <NocheMic state={state} course={course} words={language.micWords} level={level} compactLabel labelGap={12}
        onPress={ready ? () => void session.speak() : undefined} />
      <p className={`rv-say-status ${typeClass('body')}`} role="status">{status}</p>
      <p className={`rv-say-heard ${typeClass('bodyLarge')}`} data-right={right || undefined} role="status">
        {right && <NocheIcon icon="check" size={20} strokeWidth={3} />}
        {heard === null ? null : heard === '' ? <span className="rv-say-text">{wording.nothingHeard}</span> : (
          <>
            <span className="rv-say-prefix">{heardLine('').trimEnd()}</span>
            <CourseText course={course} className="rv-say-text">{heard}</CourseText>
          </>
        )}
      </p>
    </div>
  );
}
