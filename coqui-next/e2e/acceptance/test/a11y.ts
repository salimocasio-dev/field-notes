import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import type { Page } from 'playwright';

interface Finding {
  readonly screen: string;
  readonly role: string;
  readonly name: string;
  readonly width: number;
  readonly height: number;
}
interface Audit {
  readonly screen: string;
  readonly count: number;
  readonly findings: readonly Finding[];
}
const roles = [
  'button', 'link', 'tab', 'radio', 'checkbox', 'switch', 'textbox', 'combobox',
  'searchbox', 'slider', 'spinbutton', 'menuitem', 'menuitemcheckbox', 'menuitemradio',
  'option', 'listitem',
] as const;

export async function audit(page: Page, screen: string): Promise<Audit> {
  await page.evaluate(async () => { await document.fonts.ready; });
  const findings: Finding[] = [];
  let count = 0;
  for (const role of roles) {
    const controls = page.getByRole(role).and(
      role === 'listitem' || role === 'option'
        ? page.locator('button, a[href], input, [tabindex]')
        : page.locator('*'),
    );
    const sizes = await controls.evaluateAll((nodes) => nodes.map((node) => {
      const rect = node.getBoundingClientRect();
      const styles = getComputedStyle(node);
      if (node.closest(':disabled,[aria-disabled="true"],[inert]') ||
          styles.visibility !== 'visible' || styles.pointerEvents === 'none' ||
          (rect.width === 0 && rect.height === 0)) return null;
      return { width: Math.round(rect.width * 10) / 10, height: Math.round(rect.height * 10) / 10,
        small: rect.width < 48 || rect.height < 48 };
    }));
    for (const [index, size] of sizes.entries()) {
      if (size === null) continue;
      count++;
      if (!size.small) continue;
      const label = (await controls.nth(index).ariaSnapshot()).split('\n')[0] ?? '';
      findings.push({ screen, role, name: label, width: size.width, height: size.height });
    }
    const unnamed = controls.and(page.getByRole(role, { name: '', exact: true }));
    const withoutNames = await unnamed.evaluateAll((nodes) => nodes.filter((node) =>
      node.getClientRects().length > 0 && !node.closest(':disabled,[aria-disabled="true"],[inert]') &&
      getComputedStyle(node).visibility === 'visible' && getComputedStyle(node).pointerEvents !== 'none',
    ).length);
    assert.equal(withoutNames, 0, `${screen}: enabled ${role} without an accessible name`);
  }
  assert(count > 0, `${screen}: no enabled rendered controls audited`);
  return { screen, count, findings };
}

export function checkAccessibility(audits: readonly Audit[], strict: boolean): string[] {
  const findings = audits.flatMap((item) => item.findings);
  console.log(`Tap audit: ${String(audits.reduce((sum, item) => sum + item.count, 0))} controls across ${String(audits.length)} states, ${String(findings.length)} undersized`);
  for (const row of findings) console.log(`TAP ${JSON.stringify(row)}`);
  if (strict) return findings.map((row) => `Undersized tap target: ${JSON.stringify(row)}`);
  const baseline = JSON.parse(readFileSync(new URL('./tap-baseline.json', import.meta.url), 'utf8')) as Finding[];
  // Match each occurrence once. A new duplicate or a smaller target fails too.
  return findings.flatMap((row) => {
    const index = baseline.findIndex((known) => known.screen === row.screen && known.role === row.role &&
      known.name === row.name && row.width >= Math.min(known.width, 48) && row.height >= Math.min(known.height, 48));
    if (index === -1) return [`New or smaller tap target: ${JSON.stringify(row)}`];
    baseline.splice(index, 1);
    return [];
  });
}
