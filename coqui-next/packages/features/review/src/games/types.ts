import type { Language } from '@coqui/contracts';
import type { ReviewRound, ReviewSession } from '../session';
import type { Box } from '../use-box';

export interface GameProps {
  readonly language: Language;
  readonly round: ReviewRound;
  readonly session: ReviewSession;
  readonly imageUrl: (path: string) => string;
  /** The room the picture games share out, once measured. */
  readonly room: Box | null;
  /** The window is wide: pictures sit side by side. */
  readonly wide: boolean;
}
