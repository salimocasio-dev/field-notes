import { ContentCatalog } from '@coqui/content';
import { FakeClock } from '@coqui/testing';
import { CoquiProvider } from '@coqui/wiring';
import { createRoot } from 'react-dom/client';
import { WordsTab } from '../../src/index.ts';
import { Rig } from '../../test/support.tsx';

// `window.__PAL_NOW` of coqui/ref/pantallas/README.md, the clock of the Flutter dev entry (devNowMs).
const DEV_NOW_MS = 1795104000000;

// The Flutter dev entry reads only the files of tool/dev_data (make_dev_data.mjs): no datos/repaso.json and no
// word picture index, so its words are served from the review pairs. The same files here make the same list.
const NOT_IN_DEV_DATA = [/\/repaso\.json$/, /word[-_]?(pictures|assets)/i];

async function text(url: string): Promise<string> {
  const response = await fetch(url);
  if (!response.ok) throw new Error(`${String(response.status)} ${url}`);
  return response.text();
}

async function start(): Promise<void> {
  const state = new URLSearchParams(window.location.search).get('state') ?? 'curso';
  const course = new ContentCatalog((path) =>
    NOT_IN_DEV_DATA.some((pattern) => pattern.test(path))
      ? Promise.reject(new Error(`not in the Flutter dev data: ${path}`))
      : text(`/__repo/${path}`),
  );
  await course.load();
  const rig = new Rig({ course, clock: new FakeClock(DEV_NOW_MS) });
  rig.progress.import(await text(`/__seed/${state}.json`));

  const root = document.getElementById('root');
  if (root === null) throw new Error('no #root');
  createRoot(root).render(
    <CoquiProvider services={rig.services}>
      <div className="shell">
        <div className="screen">
          <WordsTab
            course={rig.course}
            progress={rig.progress}
            clock={rig.clock}
            clips={rig.clips}
            haptics={rig.haptics}
            nav={rig.nav}
            phoneVoice={rig.phoneVoice}
            wordDictionary={rig.dictionary}
          />
        </div>
        <div className="tab-bar">
          <div className="tab-bar-box">
            <div className="tab-bar-panel" />
          </div>
        </div>
      </div>
    </CoquiProvider>,
  );
}

void start();
