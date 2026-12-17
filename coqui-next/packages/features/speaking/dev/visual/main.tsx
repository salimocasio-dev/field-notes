import { NocheRoot } from '@coqui/ui';
import { CoquiProvider } from '@coqui/wiring';
import { useEffect } from 'react';
import { createRoot } from 'react-dom/client';
import {
  CallScreen,
  CallStartError,
  HablarTab,
  SpeakingProvider,
} from '../../src/index.ts';
import { createTestContext, FakeCourseCatalog } from '../../test/fakes.ts';
import './visual.css';

/** Every scenario the screenshot script knows, one per page (`?scenario=`). */
const SCENARIOS = [
  'hablar-locked',
  'hablar-unlocked',
  'hablar-low',
  'hablar-empty',
  'call-live',
  'call-long',
  'call-error',
  'call-done',
] as const;
type Scenario = (typeof SCENARIOS)[number];

const REVIEW_WORDS = [
  'agua',
  'café',
  'leche',
  'pan',
  'mesa',
  'silla',
  'puerta',
  'ventana',
  'cocina',
  'cama',
];

function catalog(): FakeCourseCatalog {
  return new FakeCourseCatalog({
    stories: {
      s1: { id: 's1', place: 'La casa', focus_words: ['hola', ...REVIEW_WORDS] },
    },
    repaso: {
      v: 1,
      frases: [],
      palabras: ['hola', ...REVIEW_WORDS].map((w) => ({ w, dilo: [{ formas: [w] }] })),
    },
  });
}

type Context = ReturnType<typeof createTestContext>;

function build(scenario: Scenario, reduceMotion: boolean): Context {
  const ctx = createTestContext({
    callsAllowed: true,
    courseCatalog: catalog(),
    ...(reduceMotion ? { speakingOptions: { reduceMotion: true } } : {}),
  });
  const openWords = (due: 'dueMouth' | 'dueEar') => {
    for (const word of REVIEW_WORDS) {
      ctx.progressStore.seedWord(word, { openForSpeaking: true, [due]: true });
    }
  };
  switch (scenario) {
    case 'hablar-locked':
      ctx.progressStore.seedUnlockedWords(12);
      break;
    case 'hablar-unlocked':
      ctx.progressStore.seedUnlockedWords(22);
      openWords('dueMouth');
      break;
    case 'hablar-low':
      ctx.progressStore.seedUnlockedWords(22);
      openWords('dueMouth');
      ctx.entitlements.minutesAllowance = 3;
      break;
    case 'hablar-empty':
      ctx.progressStore.seedUnlockedWords(22);
      openWords('dueMouth');
      ctx.entitlements.minutesAllowance = 0;
      break;
    case 'call-error':
      ctx.progressStore.seedUnlockedWords(22);
      ctx.callSession.startError = new CallStartError('serviceBusy', '503');
      break;
    case 'call-live':
    case 'call-long':
    case 'call-done':
      ctx.progressStore.seedUnlockedWords(22);
      openWords('dueEar');
      break;
  }
  return ctx;
}

const tick = (ms = 30) =>
  new Promise<void>((resolve) => {
    window.setTimeout(resolve, ms);
  });

async function until(find: () => Element | null): Promise<Element> {
  for (let attempt = 0; attempt < 200; attempt += 1) {
    const found = find();
    if (found !== null) return found;
    await tick(20);
  }
  throw new Error('scenario did not reach its state');
}

async function startCall(): Promise<void> {
  const mic = await until(() => document.querySelector('[data-testid="call-mic-stage"] button'));
  if (mic instanceof HTMLElement) mic.click();
  await tick();
}

async function drive(scenario: Scenario, ctx: Context): Promise<void> {
  const session = ctx.callSession;
  switch (scenario) {
    case 'hablar-unlocked':
    case 'hablar-low':
    case 'hablar-empty':
      await until(() => document.querySelector('.coqui-call-word'));
      break;
    case 'call-live':
      await startCall();
      session.emit({ type: 'connected' });
      session.emit({ type: 'mode', mode: 'speaking' });
      session.emit({ type: 'agentLine', text: '¿Quieres agua o café?' });
      await tick();
      session.emit({ type: 'mode', mode: 'listening' });
      session.emit({ type: 'heard', text: 'agua' });
      await tick();
      session.emit({ type: 'mode', mode: 'speaking' });
      session.emit({ type: 'agentLine', text: '¿Con leche o sin leche?' });
      await tick();
      session.emit({ type: 'mode', mode: 'listening' });
      await tick();
      break;
    case 'call-long':
      await startCall();
      session.emit({ type: 'connected' });
      session.emit({ type: 'mode', mode: 'speaking' });
      session.emit({
        type: 'agentLine',
        text: '¡Buenos días! Bienvenido a la casa. Hoy tenemos agua fresca, café caliente con leche y pan en la mesa de la cocina. Si quieres, puedes sentarte en la silla junto a la ventana o descansar un poco cerca de la cama. También abrimos la puerta para que entre aire fresco por la mañana mientras preparamos el café con leche y el pan caliente. ¿Prefieres tomar agua fría primero, un café con leche caliente en la cocina, o un poco de pan en la mesa junto a la ventana? Cuéntame qué quieres tomar hoy en la casa y si prefieres sentarte en la silla de la cocina o cerca de la puerta.',
      });
      await tick();
      session.emit({ type: 'mode', mode: 'listening' });
      session.emit({ type: 'heard', text: 'agua y café con leche' });
      await tick();
      break;
    case 'call-done': {
      await startCall();
      session.emit({ type: 'connected' });
      session.emit({ type: 'mode', mode: 'speaking' });
      session.emit({ type: 'agentLine', text: '¿Quieres agua o café?' });
      await tick();
      session.emit({ type: 'mode', mode: 'listening' });
      const help = await until(() => document.querySelector('[data-testid="call-help"] button:not(:disabled)'));
      if (help instanceof HTMLElement) help.click();
      await tick();
      session.emit({ type: 'heard', text: 'agua' });
      session.emit({ type: 'ended', reason: 'user' });
      await until(() => document.querySelector('[data-testid="call-end-back"]'));
      break;
    }
    case 'call-error':
      await startCall();
      await until(() => document.querySelector('[data-testid="call-error-back"]'));
      break;
    case 'hablar-locked':
      break;
  }
}

function Scene({ scenario, ctx }: { readonly scenario: Scenario; readonly ctx: Context }) {
  useEffect(() => {
    let live = true;
    void drive(scenario, ctx).then(async () => {
      await tick(250);
      if (live) document.documentElement.dataset['ready'] = scenario;
    });
    return () => {
      live = false;
    };
  }, [scenario, ctx]);

  const isHablar = scenario.startsWith('hablar');
  return (
    <NocheRoot>
      <CoquiProvider services={ctx.services}>
        <SpeakingProvider options={ctx.speakingOptions}>
          {isHablar ? (
            <>
              <HablarTab />
              <div className="visual-ghost-tabs" aria-hidden="true" />
            </>
          ) : (
            <CallScreen placeId="casa" />
          )}
        </SpeakingProvider>
      </CoquiProvider>
    </NocheRoot>
  );
}

const params = new URLSearchParams(window.location.search);
const requested = params.get('scenario');
const reduceMotion = params.get('reduceMotion') === '1';
const scenario = SCENARIOS.find((name) => name === requested);
const mount = document.getElementById('app');
if (mount && scenario !== undefined) {
  const ctx = build(scenario, reduceMotion);
  // No StrictMode: the driver clicks and emits once per page.
  createRoot(mount).render(<Scene scenario={scenario} ctx={ctx} />);
} else if (mount) {
  mount.textContent = `Pick one: ${SCENARIOS.join(', ')} (?scenario=...)`;
}
