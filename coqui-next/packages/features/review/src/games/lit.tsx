import type { Language } from '@coqui/contracts';
import { CourseText, type NocheTypeName } from '@coqui/ui';
import { courseOf } from '../course';
import { findWord } from '../data';

/** The sentence written out, the word bold on a lit box (and underlined in blue in Dilo). */
export function LitSentence({ language, text, word, type, underline = false }: {
  readonly language: Language;
  readonly text: string;
  readonly word: string | null;
  readonly type: NocheTypeName;
  readonly underline?: boolean;
}) {
  const at = word === null ? null : findWord(language, text, word);
  return (
    <CourseText course={courseOf(language)} as="p" type={type} className={underline ? 'rv-lit rv-lit-underline' : 'rv-lit'}>
      {at ? <>{text.slice(0, at[0])}<mark>{text.slice(at[0], at[1])}</mark>{text.slice(at[1])}</> : text}
    </CourseText>
  );
}
