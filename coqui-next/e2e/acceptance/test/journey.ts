import assert from 'node:assert/strict';
import type { Page } from 'playwright';
import { audit, checkAccessibility } from './a11y.ts';
import { button, hash, heading, paint, tab, tap } from './browser.ts';

type AuditScreen = (screen: string) => Promise<void>;

export async function startTown(page: Page, record: AuditScreen): Promise<void> {
  const welcome = page.getByRole('dialog', { name: 'Welcome to Coquí' });
  await welcome.waitFor();
  await record('Welcome · intro');
  await welcome.getByRole('button', { name: 'Next' }).tap();
  const goal = page.getByRole('dialog', { name: 'How much time a day?' });
  await goal.waitFor();
  await goal.getByRole('radio', { name: '15 min', exact: true }).tap();
  assert.equal(await goal.getByRole('radio', { name: '15 min', exact: true }).getAttribute('aria-checked'), 'true');
  await record('Welcome · goal');
  await goal.getByRole('button', { name: 'Next' }).tap();
  await page.getByRole('dialog', { name: 'Where do you start?' }).waitFor();
  await record('Welcome · start');
  await tap(page, "I'm new to Spanish");
  await heading(page, 'Your character').waitFor();
  await tap(page, 'Girl');
  assert.equal(await button(page, 'Girl').getAttribute('aria-pressed'), 'true');
  await record('Town · character');
  await tap(page, 'Start');
  await button(page, /House map, currently in El frente/).waitFor();
  await page.locator('canvas:visible').waitFor();
  assert.equal(await tab(page, 'map').getAttribute('aria-selected'), 'true');
  await record('Town · front');
  await tap(page, /House map, currently in El frente/);
  const map = page.getByRole('dialog', { name: /House map/ });
  await map.waitFor();
  assert.equal(await map.getByRole('listitem').count(), 6, 'Family House room picker');
  await record('Town · house map');
  await map.getByRole('button', { name: 'Close house map' }).tap();
  await page.waitForFunction(() => {
    const save = localStorage.getItem('coqui.town_es.town_save');
    if (!save) return false;
    const state = JSON.parse(save) as {
      currentRoomId: string; appearance: { sex: string }; worldFlags: { characterCreated?: boolean };
    };
    return state.currentRoomId === 'family_house_front' &&
      state.appearance.sex === 'female' && state.worldFlags.characterCreated === true;
  });
  assert((await page.reload())?.ok());
  await button(page, /House map, currently in El frente/).waitFor();
  assert.equal(await page.getByRole('dialog').count(), 0, 'Welcome stayed closed after cold reload');
  await record('Town · after reload');
}

async function wordsAndReview(page: Page, record: AuditScreen): Promise<void> {
  await tab(page, 'words').tap();
  await heading(page, 'Palabras').waitFor();
  const speaking = page.getByRole('tab', { name: 'Speaking', exact: true });
  await speaking.tap();
  assert.equal(await speaking.getAttribute('aria-selected'), 'true');
  await record('Words · speaking skill');
  await page.getByRole('tab', { name: 'Listening', exact: true }).tap();
  await tap(page, '+ Add a word');
  const dialog = page.getByRole('dialog', { name: 'Add a word' });
  await dialog.getByRole('textbox', { name: 'A word in Spanish' }).fill('semilla');
  await record('Words · add word');
  await dialog.getByRole('button', { name: 'Add to Repaso' }).tap();
  await dialog.waitFor({ state: 'hidden' });
  await heading(page, 'When your 1 word comes back').waitFor();
  await record('Words · listening skill');
  await tap(page, '1 word comes back today, Start review');
  await heading(page, 'Review').waitFor();
  assert.equal(hash(page), '#/repaso');
  await page.getByText('semilla', { exact: true }).first().waitFor();
  await record('Review · due word');
  await tap(page, 'Close review');
  await heading(page, 'Palabras').waitFor();
}

async function libraryAndVideo(page: Page, record: AuditScreen): Promise<void> {
  await tab(page, 'library').tap();
  await heading(page, 'Library').waitFor();
  assert(await page.getByRole('region', { name: 'Books' }).getByRole('button', { name: 'La familia' }).isEnabled());
  await record('Library · shelves');
  await tap(page, '+ Add your own');
  await heading(page, 'Add your own').waitFor();
  assert.equal(hash(page), '#/importar');
  await record('Library · import options');
  await tap(page, 'Close');
  await heading(page, 'Library').waitFor();
  await tap(page, 'All videos');
  await heading(page, 'Videos').waitFor();
  assert.equal(hash(page), '#/videos');
  const input = page.getByRole('textbox', { name: 'YouTube link' });
  assert(await button(page, 'Open').isDisabled(), 'Empty video form is disabled');
  await input.fill('invalid-video-link');
  await tap(page, 'Open');
  await page.getByText('That is not a YouTube video or playlist link.', { exact: true }).waitFor();
  assert.equal(hash(page), '#/videos');
  await record('Video · invalid link');
  await tap(page, 'Back to library');
  await heading(page, 'Library').waitFor();
}

// The Level Check ported to the Flutter design (VP08) replaces the heading-and-"Start <skill>" screens, so the journey
// detects which version is showing and holds both to the same steps. Drop the old branch once VP08 is on main.
async function isPortedCheck(page: Page): Promise<boolean> {
  const old = button(page, 'Start reading');
  const ported = button(page, /^Reading,/);
  await old.or(ported).first().waitFor();
  return (await ported.count()) > 0;
}

async function checkQuestion(page: Page, number: number, ported: boolean): Promise<void> {
  const label = `Question ${String(number)} of 5`;
  await (ported ? page.getByText(label, { exact: true }) : heading(page, label)).waitFor();
}

async function speakingAndCheck(page: Page, record: AuditScreen): Promise<void> {
  await tab(page, 'speak').tap();
  await heading(page, 'Hablar').waitFor();
  await page.getByText('0 of 20', { exact: true }).waitFor();
  await record('Speaking · practice gate');
  await tap(page, 'Play in the Town');
  await button(page, /House map, currently in El frente/).waitFor();

  await tab(page, 'me').tap();
  await heading(page, 'Me').waitFor();
  assert.equal(await page.getByRole('radio', { name: '15 min', exact: true }).getAttribute('aria-checked'), 'true');
  await record('Profile · minutes and progress');
  await tap(page, 'Start');
  await heading(page, 'Level check').waitFor();
  assert.equal(hash(page), '#/nivel');
  const ported = await isPortedCheck(page);
  for (const skill of ['Reading', 'Listening', 'Writing', 'Speaking']) {
    const start = ported ? button(page, new RegExp(`^${skill},`)) : button(page, `Start ${skill.toLowerCase()}`);
    assert(await start.isEnabled(), `Shipped Check paper: ${skill.toLowerCase()}`);
  }
  await record('Check · four papers');
  await tap(page, ported ? /^Reading,/ : 'Start reading');
  await checkQuestion(page, 1, ported);
  await tap(page, /Porque va a buscar a su mamá al aeropuerto/);
  await page.getByText('1 of 5 answered', { exact: true }).waitFor();
  await tap(page, 'Next');
  await checkQuestion(page, 2, ported);
  await record('Check · reading task');
  if (ported) {
    await tap(page, 'Leave the test');
  } else {
    await tap(page, 'Back');
  }
  await tap(page, 'Leave for now');
  await heading(page, 'Level check').waitFor();
  await tap(page, 'Back');
  await heading(page, 'Me').waitFor();
}

async function assertArabic(page: Page, defects: string[], moment: string): Promise<void> {
  const wordsLabel = tab(page, 'words').locator('[lang="ar"][dir="rtl"]');
  await wordsLabel.waitFor();
  assert.equal(await wordsLabel.innerText(), 'الكلمات');
  assert.deepEqual(await page.locator('[role=tab][data-tab]').evaluateAll((nodes) =>
    nodes.slice().sort((a, b) => a.getBoundingClientRect().left - b.getBoundingClientRect().left).
      map((node) => node.getAttribute('data-tab')),
  ), ['library', 'words', 'map', 'speak', 'me'], 'Fixed shell tab order with Arabic labels');

  const root = await page.locator('[data-noche-root]').evaluate((node) => ({
    dir: node.getAttribute('dir'), computed: getComputedStyle(node).direction,
  }));
  if (root.dir !== 'rtl' || root.computed !== 'rtl') {
    const detail = `Arabic app root ${moment}: dir=${String(root.dir)}, computed=${root.computed}; expected rtl/rtl`;
    // Only the reproduced root defect (both values ltr) is a CI baseline.
    assert.deepEqual(root, { dir: 'ltr', computed: 'ltr' }, detail);
    defects.push(detail);
  }
}

export async function exerciseFeatures(page: Page, record: AuditScreen, defects: string[]): Promise<void> {
  await wordsAndReview(page, record);
  await libraryAndVideo(page, record);
  await speakingAndCheck(page, record);
  await tap(page, 'Spanish. Change language.');
  await page.getByRole('dialog', { name: 'Your languages' }).waitFor();
  await record('Profile · languages');
  await tap(page, 'Add Arabic');
  await assertArabic(page, defects, 'after selection');
  assert((await page.reload())?.ok());
  await assertArabic(page, defects, 'after reload');
  await tab(page, 'words').tap();
  const words = page.getByTestId('words-tab');
  await words.waitFor();
  assert.equal(await words.getAttribute('dir'), 'rtl');
  await record('Words · Arabic');
}

export async function verifyReducedMotion(page: Page): Promise<void> {
  const pill = page.locator('.tab-pill-slot');
  await page.emulateMedia({ reducedMotion: 'no-preference' });
  await tab(page, 'words').tap();
  await heading(page, 'Palabras').waitFor();
  await paint(page);

  // Wait for a genuine transform transition from a single tab change, and
  // verify the reduced state reaches the same position with no transition.
  await pill.evaluate(async (node) => {
    await Promise.all(node.getAnimations().map((animation) => animation.finished));
  });
  const original = await pill.evaluate((node) => getComputedStyle(node).transform);
  const transition = page.evaluate(() => new Promise<number>((resolve) => {
    const node = document.querySelector('.tab-pill-slot');
    const timer = setTimeout(() => { resolve(0); }, 8000);
    node?.addEventListener('transitionend', (event) => {
      if (event.target !== node || (event as TransitionEvent).propertyName !== 'transform') return;
      clearTimeout(timer);
      resolve((event as TransitionEvent).elapsedTime);
    });
  }));
  await tab(page, 'me').tap();
  await heading(page, 'Me').waitFor();
  const duration = await transition;
  assert(duration > 0, 'Normal mode produced a completed transform transition');
  const destination = await pill.evaluate((node) => getComputedStyle(node).transform);
  assert.notEqual(destination, original, 'The normal pill actually moved');

  await page.emulateMedia({ reducedMotion: 'reduce' });
  await tab(page, 'words').tap();
  await paint(page);
  assert.equal(await pill.evaluate((node) => getComputedStyle(node).transform), original);
  await tab(page, 'me').tap();
  const reduced = await pill.evaluate((node) => ({
    position: getComputedStyle(node).transform,
    duration: getComputedStyle(node).transitionDuration,
    animations: node.getAnimations().length,
  }));
  assert.deepEqual(reduced, { position: destination, duration: '0s', animations: 0 });
  console.log(`Tab indicator: ${String(duration * 1000)}ms actual normal transition, 0ms reduced`);
  await tab(page, 'map').tap();
  await button(page, /House map, currently in El frente/).waitFor();
}

export function acceptanceAudit(page: Page, strict: boolean) {
  const audits: Awaited<ReturnType<typeof audit>>[] = [];
  return {
    record: async (screen: string): Promise<void> => { audits.push(await audit(page, screen)); },
    findings: () => checkAccessibility(audits, strict),
  };
}
