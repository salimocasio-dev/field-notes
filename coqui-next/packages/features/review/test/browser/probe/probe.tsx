import { NocheRoot } from '@coqui/ui';
import type { CSSProperties } from 'react';
import { createRoot } from 'react-dom/client';
import { ReviewScreen } from '../../../src/review-screen';
import { services, type Scenario } from './fixtures';

const query = new URLSearchParams(window.location.search);
const states: Readonly<Record<string, Partial<Scenario>>> = {
  start: {},
  'start-card': { count: 0, added: [['zapato', 'shoe'], ['parcha', 'passion fruit'], ['mango', 'mango'], ['china', 'orange'], ['guagua', 'bus']] },
  'short-start-card': { count: 0, added: [['zapato', 'shoe'], ['parcha', 'passion fruit'], ['china', 'orange']] },
  scored: { count: 6 },
  meaning: { count: 0, added: [['zapato', 'shoe'], ['parcha', 'passion fruit'], ['mango', 'mango'], ['china', 'orange'], ['guagua', 'bus']] },
  build: { count: 6, bonus: 'build' },
  match: { count: 6, bonus: 'match' },
  say: { count: 6, bonus: 'say' },
  'say-long': { count: 6, bonus: 'say' },
  hear: { count: 6, bonus: 'hear' },
  where: { count: 6, bonus: 'where' },
  end: { count: 1 },
  empty: { count: 0, canAdd: true },
  'empty-back': { count: 0 },
  unavailable: { unavailable: true },
};
const base: Scenario = { count: 6, added: [], bonus: 'build', unavailable: false, canAdd: false };
const scenario: Scenario = { ...base, ...states[query.get('state') ?? 'start'] };
const { options, host } = services(scenario);
if (query.get('state') === 'say-long') {
  host.speechListener.outcomes.push({
    alternatives: ['esta es una frase muy larga que nadie dijo y que no cabe en una sola linea de un telefono'],
    error: null, msToSound: 300, confidence: 0.9,
  });
}
const nothing = (): void => undefined;
const image = (path: string): string => {
  const name = path.split('/').pop()?.replace('.png', '') ?? '';
  const hue = Array.from({ length: name.length }, (_, index) => name.charCodeAt(index)).reduce((sum, code) => sum + code, 0) * 37 % 360;
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 200"><rect width="200" height="200" fill="hsl(${String(hue)} 45% 40%)"/><text x="100" y="118" font-size="44" text-anchor="middle" fill="white" font-family="sans-serif">${name.slice(0, 7)}</text></svg>`;
  return `data:image/svg+xml,${encodeURIComponent(svg)}`;
};

const screen = (
  <ReviewScreen services={scenario.unavailable ? null : options} onClose={nothing} imageUrl={image}
    {...(scenario.canAdd ? { onAddWord: nothing } : {})} />
);

/**
 * The app's shell: Review sits in `.coqui-screen` (apps/coqui/src/app.css), a centred column of at most 480 px
 * that fills the height and has no `bleed`. The values are copied from that rule. `?host=wide` leaves the
 * wrapper out, as a host that gives the screen the whole window would.
 */
const shell: CSSProperties = { position: 'absolute', inset: 0, overflow: 'hidden auto', maxInlineSize: 480, marginInline: 'auto' };

createRoot(document.getElementById('app') ?? document.body).render(
  <NocheRoot>
    {query.get('host') === 'wide' ? screen : <div className="coqui-screen" style={shell}>{screen}</div>}
  </NocheRoot>,
);
document.documentElement.dataset['ready'] = 'true';
