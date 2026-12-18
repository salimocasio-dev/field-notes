import type { Language } from '@coqui/contracts';
import type { CourseLanguage } from '@coqui/ui';

export function courseOf(language: Language): CourseLanguage {
  return { lang: language.code, dir: language.direction, script: language.script };
}
