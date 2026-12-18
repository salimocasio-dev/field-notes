import type { NocheIconData, NocheIconName } from '@coqui/ui';
import type { CheckSkill } from '@coqui/progress';

const stroked = (d: string) => ({ d, fill: false, stroke: true });

// The three icons of the Flutter `CheckIcons` (24 x 24 viewBox), drawn with the same paths.
export const checkIcons = {
  ear: {
    shapes: [stroked('M7 9a5 5 0 0 1 10 0c0 3-3 4-3 7a3 3 0 0 1-5.5 1.6'), stroked('M10 9.5a2 2 0 0 1 4 0')],
    strokeWidth: 2, viewBox: 24, matchTextDirection: false,
  },
  pencil: {
    shapes: [stroked('M4 20l1-4L16 5l3 3L8 19z'), stroked('M14 7l3 3')],
    strokeWidth: 2, viewBox: 24, matchTextDirection: false,
  },
  chevronForward: {
    shapes: [stroked('M9 5l7 7-7 7')],
    strokeWidth: 2.2, viewBox: 24, matchTextDirection: true,
  },
} as const satisfies Record<string, NocheIconData>;

/** The icon of each skill, on the start screen and the exam page. */
export function skillIcon(skill: CheckSkill): NocheIconName | NocheIconData {
  switch (skill) {
    case 'reading': return 'library';
    case 'listening': return checkIcons.ear;
    case 'writing': return checkIcons.pencil;
    case 'speaking': return 'mic';
  }
}
