import type { SpeechFinalizer } from './speech-finalizer.ts';
import type { Language } from '@coqui/contracts';
import type { Confirmation, PictureResolver } from './components.tsx';
import type { ExamPaperSession } from './exam-session.ts';
import type { AssessmentRun } from './run.ts';
import type { MediaServices } from './use-media.ts';

export interface PaperContext {
  readonly run: AssessmentRun;
  readonly language: Language;
  readonly media: MediaServices;
  readonly picture: PictureResolver;
  readonly audioReady: Promise<boolean> | undefined;
  readonly speech: SpeechFinalizer;
  readonly active: () => boolean;
  readonly live: () => boolean;
  readonly change: (patch: Partial<ExamPaperSession>) => boolean;
  readonly finish: () => void;
  readonly nextTask: () => void;
  readonly confirm: (request: Confirmation) => void;
  readonly micFailed: () => void;
  readonly leave: () => void;
}
