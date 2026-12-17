import { NocheRoot } from '@coqui/ui';
import { createRoot } from 'react-dom/client';
import { ReviewScreen } from '../../../src/review-screen';
import { services, type Scenario } from './fixtures';

const query = new URLSearchParams(window.location.search);
const states: Readonly<Record<string, Partial<Scenario>>> = {
  start: {},
  'start-card': { count: 0, added: [['zapato', 'shoe'], ['parcha', 'passion fruit'], ['mango', 'mango'], ['china', 'orange'], ['guagua', 'bus']] },
  scored: { count: 6 },
  meaning: { count: 0, added: [['zapato', 'shoe'], ['parcha', 'passion fruit'], ['mango', 'mango'], ['china', 'orange'], ['guagua', 'bus']] },
  build: { count: 6, bonus: 'build' },
  match: { count: 6, bonus: 'match' },
  say: { count: 6, bonus: 'say' },
  hear: { count: 6, bonus: 'hear' },
  where: { count: 6, bonus: 'where' },
  end: { count: 1 },
  empty: { count: 0, canAdd: true },
  'empty-back': { count: 0 },
  unavailable: { unavailable: true },
};
const base: Scenario = { count: 6, added: [], bonus: 'build', unavailable: false, canAdd: false };
const scenario: Scenario = { ...base, ...states[query.get('state') ?? 'start'] };
const { options } = services(scenario);
const nothing = (): void => undefined;
const image = (path: string): string => {
  const name = path.split('/').pop()?.replace('.png', '') ?? '';
  const hue = Array.from({ length: name.length }, (_, index) => name.charCodeAt(index)).reduce((sum, code) => sum + code, 0) * 37 % 360;
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 200"><rect width="200" height="200" fill="hsl(${String(hue)} 45% 40%)"/><text x="100" y="118" font-size="44" text-anchor="middle" fill="white" font-family="sans-serif">${name.slice(0, 7)}</text></svg>`;
  return `data:image/svg+xml,${encodeURIComponent(svg)}`;
};

createRoot(document.getElementById('app') ?? document.body).render(
  <NocheRoot>
    <ReviewScreen services={scenario.unavailable ? null : options} onClose={nothing} imageUrl={image}
      {...(scenario.canAdd ? { onAddWord: nothing } : {})} />
  </NocheRoot>,
);
document.documentElement.dataset['ready'] = 'true';
