import type { Language } from '@coqui/contracts';
import { CourseText, NocheIcon, NocheIconButton, NocheMic, NocheOutlineButton } from '@coqui/ui';
import type { ReactNode } from 'react';
import { findWord } from './data';
import { isChoice, type BuildItem, type ChoiceItem, type MatchItem, type SayItem } from './items';
import type { ReviewRound, ReviewSession } from './session';

import { instruction, wording } from './wording';

interface GameProps {
  readonly language: Language;
  readonly round: ReviewRound;
  readonly session: ReviewSession;
  readonly imageUrl: (path: string) => string;
}

function Tile({
  children, label, mode, onPress, number,
}: {
  readonly children: ReactNode;
  readonly label?: string | undefined;
  readonly mode?: 'wrong' | 'right' | 'point' | 'selected' | 'dim' | undefined;
  readonly onPress?: (() => void) | undefined;
  readonly number?: number | undefined;
}) {
  const status = mode === 'point' ? 'Touch here' : mode === 'wrong' ? 'Incorrect' :
    mode === 'right' ? (number === undefined ? 'Correct' : `Match ${String(number)}`) : undefined;
  return (
    <button
      type="button"
      className="noche-pressable review-tile"
      data-mark={mode}
      aria-label={label}
      aria-pressed={mode === 'selected' ? true : undefined}
      disabled={!onPress}
      onClick={onPress}
    >
      {children}
      {status && (
        <span className="review-badge">
          <span className="review-sr">{status}</span>
          {number ?? (mode === 'point' ? <span aria-hidden="true">☞</span> :
            <NocheIcon icon={mode === 'wrong' ? 'close' : 'check'} size={16} />)}
        </span>
      )}
    </button>
  );
}

function ChoiceGame({ item, round, language, session, imageUrl }: GameProps & { readonly item: ChoiceItem }) {
  const pictures = item.kind === 'cual' || item.kind === 'where';
  const windowedPicture = item.kind === 'where' && item.choices.length === 3
    ? item.choices.findLastIndex((_, index) => index !== item.answer) : -1;
  return (
    <div className={pictures ? 'review-pictures' : 'review-choices'} data-count={item.choices.length}>
      {item.choices.map((choice, index) => {
        const ready = round.phase === 'answering';
        const correct = item.answer === index;
        const wrong = round.chosen === index && !correct;
        const guiding = ready && round.guided;
        const fixing = round.phase === 'correcting' && correct;
        const pointed = fixing || (guiding && correct);
        const resolved = round.phase === 'reveal';
        const mode = wrong ? 'wrong' : pointed ? 'point' : resolved ? (correct ? 'right' : 'dim') : undefined;
        return (
          <div className="review-choice" key={choice.picture ?? choice.label} data-hide-narrow={index === windowedPicture || undefined}>
            <Tile
              label={pictures ? `Picture ${String(index + 1)}${fixing ? ', touch to correct' : pointed ? ', touch here' : ''}` : undefined}
              mode={mode}
              onPress={(ready && (!guiding || correct)) || fixing ? () => { session.choose(index); } : undefined}
            >
              {choice.picture ? <img src={imageUrl(choice.picture)} alt="" /> :
                item.kind === 'meaning' ? <span lang="en">{choice.label}</span> :
                  <CourseText course={{ lang: language.code, dir: language.direction, script: language.script }}>{choice.label}</CourseText>}
            </Tile>
            {choice.speaker && (
              <NocheIconButton icon="speaker" label={`Play ${choice.label}`}
                onPress={ready && !round.playing ? () => { session.speaker(index); } : undefined} />
            )}
          </div>
        );
      })}
    </div>
  );
}

function BuildGame({ item, language, round, session }: GameProps & { readonly item: BuildItem }) {
  const placed = new Set(round.placed);
  // A hidden duplicate tray reserves the wrapped answer's height at the current width and text size.
  return (
    <div className="review-build">
      <div className="review-tray">
        <div className="review-tiles review-tray-measure" aria-hidden="true">
          {item.order.map((word, index) => <Tile key={`${String(index)}:${word}`}><CourseText course={{ lang: language.code, dir: language.direction, script: language.script }}>{word}</CourseText></Tile>)}
        </div>
        <div className="review-tiles review-tray-answer" aria-label="Your sentence" aria-live="polite" dir={language.direction}>
          {round.placed.map((index) => (
            <Tile mode="right" key={index}><CourseText course={{ lang: language.code, dir: language.direction, script: language.script }}>{item.pool[index]}</CourseText></Tile>
          ))}
        </div>
      </div>
      <div className="review-tiles" dir={language.direction}>
        {item.pool.map((word, index) => (
          <div key={`${String(index)}:${word}`} className={placed.has(index) ? 'review-tile-placed' : undefined}>
            <Tile mode={round.flash === index ? 'wrong' : undefined}
              onPress={round.phase === 'answering' && !placed.has(index) ? () => { session.choose(index); } : undefined}>
              <CourseText course={{ lang: language.code, dir: language.direction, script: language.script }}>{word}</CourseText>
            </Tile>
          </div>
        ))}
      </div>
    </div>
  );
}

function MatchGame({ item, language, round, session }: GameProps & { readonly item: MatchItem }) {
  const ready = round.phase === 'answering';
  return (
    <div className="review-match">
      <div className="review-match-column">
        {item.clips.map((clip, index) => {
          const matched = round.matched.findIndex(({ sound }) => sound === index) + 1;
          const selected = round.selected === index;
          const mark = matched ? 'right' : selected ? (round.flash === null ? 'selected' : 'wrong') : undefined;
          return (
            <Tile key={clip.id} label={`Play sound ${String(index + 1)}${matched ? `, match ${String(matched)}` : ''}`} mode={mark}
              number={matched || undefined} onPress={ready && !matched ? () => { session.speaker(index); } : undefined}>
              <NocheIcon icon="speaker" size={24} />
            </Tile>
          );
        })}
      </div>
      <div className="review-match-column">
        {item.order.map((word, index) => {
          const matched = round.matched.findIndex(({ tile }) => tile === index) + 1;
          return (
            <Tile key={word} mode={matched ? 'right' : round.flash === index ? 'wrong' : undefined}
              number={matched || undefined} onPress={ready && round.selected !== null && !matched ? () => { session.choose(index); } : undefined}>
              <CourseText course={{ lang: language.code, dir: language.direction, script: language.script }}>{item.words[word]}</CourseText>
            </Tile>
          );
        })}
      </div>
    </div>
  );
}

function SayGame({ item, language, round, session }: GameProps & { readonly item: SayItem }) {
  const ready = round.phase === 'answering';
  const state = round.phase === 'prompt' || round.phase === 'opening' ? 'theySpeak' :
    round.phase === 'listening' ? 'listening' : round.phase === 'thinking' ? 'thinking' :
      round.speechResult ?? 'ready';
  return (
    <div className="review-say">
      {round.phase !== 'opening' && <LitSentence language={language} text={item.text} word={item.word} />}
      <NocheMic state={state} course={{ lang: language.code, dir: language.direction, script: language.script }} words={language.micWords}
        onPress={ready ? () => void session.speak() : undefined} />
      <div className="review-transcript" role="status">
        {round.transcript && <>{wording.heard} <CourseText course={{ lang: language.code, dir: language.direction, script: language.script }}>{round.transcript}</CourseText></>}
        {round.speechResult === 'notYet' && ready && <div>{wording.tryAgain}</div>}
      </div>
    </div>
  );
}

export function LitSentence({ language, text, word }: { readonly language: Language; readonly text: string; readonly word: string }) {
  const at = findWord(language, text, word);
  return (
    <CourseText course={{ lang: language.code, dir: language.direction, script: language.script }} as="p" type="lessonLine">
      {at ? <>{text.slice(0, at[0])}<mark>{text.slice(at[0], at[1])}</mark>{text.slice(at[1])}</> : text}
    </CourseText>
  );
}

export function RoundGame(props: GameProps & { readonly streak: number }) {
  const { item, phase, playing, target } = props.round;
  const { session, language } = props;
  const replay = !playing && (phase === 'answering' || phase === 'reveal');
  const reveal = phase === 'reveal' && item.kind !== 'match' && item.kind !== 'say';
  return (
    <>
      <div className="review-instruction" aria-live="polite">
        <p>{instruction(item)}</p>
        <div className="review-streak">
          {props.streak >= 3 && <span><NocheIcon icon="flame" size={16} />{props.streak} in a row</span>}
        </div>
      </div>
      <div className="review-prompt">
        {item.kind !== 'match' && (
          <NocheIconButton icon="speaker" label={playing ? wording.playing : wording.replay}
            onPress={replay ? () => { session.replay(); } : undefined} />
        )}
        {item.kind === 'meaning' && (
          <>
            <CourseText course={{ lang: language.code, dir: language.direction, script: language.script }} as="p" type="lessonLine">{item.word}</CourseText>
            {target?.added && <span className="review-added">{wording.added}</span>}
          </>
        )}
      </div>
      {isChoice(item) && <ChoiceGame {...props} item={item} />}
      {item.kind === 'build' && <BuildGame {...props} item={item} />}
      {item.kind === 'match' && <MatchGame {...props} item={item} />}
      {item.kind === 'say' && <SayGame {...props} item={item} />}
      <div className="review-reveal" data-testid="reveal" aria-live="polite">
        {reveal && <LitSentence language={language} text={item.text} word={item.word} />}
      </div>
      {item.kind === 'say' && phase !== 'reveal' && (
        <div data-testid="review-skip-speaking">
          <NocheOutlineButton label={wording.cantSpeak} onPress={() => { session.skipSpeech(); }} />
        </div>
      )}
    </>
  );
}

export function isScoredRound(round: ReviewRound): boolean {
  return round.item.kind === 'cual' || round.item.kind === 'hear' || round.item.kind === 'meaning';
}
