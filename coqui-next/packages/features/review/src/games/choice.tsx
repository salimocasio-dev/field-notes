import { CourseText } from '@coqui/ui';
import type { ChoiceItem, ReviewChoice } from '../items';
import { courseOf } from '../course';
import { REPASO_GAP, WHERE_ASPECT, WHERE_GAP, pictureChoiceWidth, whereChoiceCount } from '../layout';
import { AddedBadge } from '../pieces';
import { SpeakerTile, Tile, type TileMark } from '../tiles';
import { vars } from '../vars';
import type { GameProps } from './types';
import './choice.css';

type ChoiceProps = GameProps & { readonly item: ChoiceItem };

interface Look {
  readonly mark: TileMark | undefined;
  readonly press: (() => void) | undefined;
  readonly fixing: boolean;
  readonly pointed: boolean;
}

/** How a choice looks and whether it can be touched: the same rules for pictures and word tiles. */
function lookOf({ item, round, session }: ChoiceProps, index: number): Look {
  const ready = round.phase === 'answering';
  const correct = item.answer === index;
  const wrong = round.chosen === index && !correct;
  const guiding = ready && round.guided;
  const fixing = round.phase === 'correcting' && correct;
  const pointed = fixing || (guiding && correct);
  const resolved = round.phase === 'reveal';
  const mark = wrong ? 'wrong' : pointed ? 'point' : resolved ? (correct ? 'right' : 'dim') : undefined;
  const press = (ready && (!guiding || correct)) || fixing ? () => { session.choose(index); } : undefined;
  return { mark, press, fixing, pointed };
}

/** ¿Cuál? and ¿Dónde?: pictures one above the other (side by side when wide), sized to the room left. */
function Pictures(props: ChoiceProps) {
  const { item, imageUrl, room, wide } = props;
  const where = item.kind === 'where';
  const aspect = where ? WHERE_ASPECT : 1;
  const gap = where ? WHERE_GAP : REPASO_GAP;
  const fits = where && room ? whereChoiceCount({ ...room, sideBySide: wide }) : 3;
  // Three pictures need 150 px each: when the room says two, a wrong one is not drawn.
  const hidden = where && item.choices.length === 3 && fits === 2
    ? item.choices.findLastIndex((_, index) => index !== item.answer) : -1;
  const shown = item.choices.length - (hidden === -1 ? 0 : 1);
  const width = room ? pictureChoiceWidth({ count: shown, ...room, gap, aspect, sideBySide: wide }) : null;
  return (
    <div className="rv-pics" data-side={wide || undefined} style={width === null ? undefined : vars({ '--pw': `${String(width)}px` })}>
      {item.choices.map((choice: ReviewChoice, index) => {
        if (index === hidden) return null;
        const look = lookOf(props, index);
        return (
          <Tile key={choice.picture ?? choice.label} variant="picture" shape={where ? 'where' : 'square'} mark={look.mark}
            label={`Picture ${String(index + 1)}${look.fixing ? ', touch to correct' : look.pointed ? ', touch here' : ''}`}
            onPress={look.press}>
            {choice.picture && <img src={imageUrl(choice.picture)} alt="" />}
          </Tile>
        );
      })}
    </div>
  );
}

/** ¿Qué oyes?: three written tiles, each with its speaker inside, at the end. */
function Words({ language, ...props }: ChoiceProps) {
  const { item, session } = props;
  const course = courseOf(language);
  const meaning = item.kind === 'meaning';
  return (
    <div className="rv-tiles-column" dir={meaning ? 'ltr' : language.direction}>
      {item.choices.map((choice, index) => {
        const look = lookOf({ language, ...props }, index);
        const speaker = choice.speaker && !look.pointed ? {
          label: `Play ${choice.label}`,
          // The session takes a press only while the round is asked and no sound is playing (session.speaker).
          onPress: props.round.phase === 'answering' && !props.round.playing ? () => { session.speaker(index); } : undefined,
        } : null;
        return (
          <SpeakerTile key={choice.label} speaker={speaker}
            tile={(
              <Tile mark={look.mark} onPress={look.press} endRoom={speaker !== null || look.pointed || meaning}>
                {meaning ? <span lang="en">{choice.label}</span> : <CourseText course={course}>{choice.label}</CourseText>}
              </Tile>
            )} />
        );
      })}
    </div>
  );
}

/** ¿Qué significa?: the word in a panel card, with "You added this" above it, then three English meanings. */
function Meaning(props: ChoiceProps) {
  const { item, language, round } = props;
  return (
    <div className="rv-meaning">
      <div className="rv-card rv-prompt-card" data-testid="meaning-prompt">
        {round.target?.added && <AddedBadge />}
        <CourseText course={courseOf(language)} as="p" type="pageTitle" className="rv-prompt-word">{item.word}</CourseText>
      </div>
      <Words {...props} />
    </div>
  );
}

export function ChoiceGame(props: ChoiceProps) {
  const { item } = props;
  if (item.kind === 'cual' || item.kind === 'where') return <Pictures {...props} />;
  if (item.kind === 'meaning') return <Meaning {...props} />;
  return <Words {...props} />;
}
