import type { Language } from '@coqui/contracts';
import { courseAttributes, typeClass } from '@coqui/ui';
import { courseOf } from './course';
import { BuildGame } from './games/build';
import { ChoiceGame } from './games/choice';
import { LitSentence } from './games/lit';
import { MatchGame } from './games/match';
import { SayGame } from './games/say';
import { isChoice, type ReviewItem } from './items';
import { StreakChip } from './pieces';
import { RoundSpeaker } from './speaker';
import type { ReviewRound, ReviewSession } from './session';
import { useBox, useWide } from './use-box';
import { allInstructions, instruction } from './wording';
import './round.css';

export interface RoundGameProps {
  readonly round: ReviewRound;
  readonly session: ReviewSession;
  readonly language: Language;
  readonly imageUrl: (path: string) => string;
  readonly streak: number;
  readonly muted: boolean;
}

export function isScoredRound(round: ReviewRound): boolean {
  return round.item.kind === 'cual' || round.item.kind === 'hear' || round.item.kind === 'meaning';
}

/** What the reveal shows once an item is answered (repaso_screen.dart `_reveal`): its sentence, with the word lit or not. */
export function revealOf(item: ReviewItem): { readonly text: string; readonly word: string | null } | null {
  switch (item.kind) {
    case 'cual':
    case 'hear':
      return { text: item.text, word: item.word };
    case 'build':
    case 'where':
      return { text: item.text, word: null };
    case 'meaning':
    case 'match':
    case 'say':
      return null;
  }
}

/** The line saying what to do, as high as the tallest of them, and the streak chip's place at its end. */
function Instruction({ item, streak }: { readonly item: ReviewItem; readonly streak: number }) {
  return (
    <div className="rv-instruction" aria-live="polite">
      <span className="rv-instruction-spacer" aria-hidden="true" />
      <div className="rv-instruction-text">
        {allInstructions.map((line) => <span key={line} className={`rv-sizer ${typeClass('bodyLarge')}`} data-text={line} aria-hidden="true" />)}
        <p className={typeClass('bodyLarge')}>{instruction(item)}</p>
      </div>
      <StreakChip count={streak} />
    </div>
  );
}

/** The reveal: a place of its own, as high as the sentence it will show, empty until the item is answered. */
function Reveal({ round, language }: { readonly round: ReviewRound; readonly language: Language }) {
  const reveal = revealOf(round.item);
  return (
    <div className={`rv-reveal ${typeClass('lessonPrompt')}`} data-testid="reveal" aria-live="polite"
      data-text={reveal?.text} {...courseAttributes(courseOf(language))}>
      {reveal !== null && round.phase === 'reveal' && (
        <LitSentence language={language} text={reveal.text} word={reveal.word} type="lessonPrompt" />
      )}
    </div>
  );
}

/**
 * One game, in one fixed layout from the moment it is asked, and nothing moves when it is touched: the line
 * saying what to do and the chip's place, the round speaker (the same in every game that plays a sentence),
 * the game's own area, the reveal.
 */
export function RoundGame({ round, session, language, imageUrl, streak, muted }: RoundGameProps) {
  const { item, phase, playing } = round;
  const [measure, room] = useBox();
  const [place, wide] = useWide();
  const game = { round, session, language, imageUrl, room, wide };
  const fits = item.kind === 'cual' || item.kind === 'where';
  return (
    <div className="rv-round" data-kind={item.kind} ref={place}>
      <Instruction item={item} streak={streak} />
      {item.kind !== 'match' && (
        <RoundSpeaker playing={playing && !muted} onReplay={!playing && (phase === 'answering' || phase === 'reveal') ? () => { session.replay(); } : undefined} />
      )}
      <div className="rv-area" data-fit={fits || undefined} data-side={(fits && wide) || undefined} ref={fits ? measure : undefined}>
        {isChoice(item) && <ChoiceGame {...game} item={item} />}
        {item.kind === 'build' && <BuildGame {...game} item={item} />}
        {item.kind === 'match' && <MatchGame {...game} item={item} />}
        {item.kind === 'say' && <SayGame {...game} item={item} />}
      </div>
      <Reveal round={round} language={language} />
    </div>
  );
}
