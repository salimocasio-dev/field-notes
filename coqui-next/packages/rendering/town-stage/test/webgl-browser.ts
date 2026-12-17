import { access, readdir } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { chromium, type Browser } from 'playwright';

const LAUNCH_ARGS = [
  '--mute-audio',
  '--enable-unsafe-swiftshader',
  '--use-angle=swiftshader',
  '--enable-webgl',
];

async function findCachedHeadlessShell(): Promise<string | null> {
  const cacheRoot = path.join(os.homedir(), 'Library', 'Caches', 'ms-playwright');
  const entries = await readdir(cacheRoot).catch(() => [] as string[]);
  const shellDirs = entries
    .filter((name) => name.startsWith('chromium_headless_shell-'))
    .sort()
    .reverse();

  for (const dir of shellDirs) {
    const candidate = path.join(
      cacheRoot,
      dir,
      'chrome-headless-shell-mac-arm64',
      'chrome-headless-shell',
    );
    const exists = await access(candidate).then(
      () => true,
      () => false,
    );
    if (exists) {
      return candidate;
    }
  }
  return null;
}

export async function launchHeadlessChromium(): Promise<Browser> {
  if (!process.env['CI']) {
    const found = await access(chromium.executablePath()).then(
      () => true,
      () => false,
    );
    if (found) {
      try {
        return await chromium.launch({ headless: true, args: LAUNCH_ARGS });
      } catch {
        // Fall through to cached headless shell or installed Chrome.
      }
    }
    const cachedShell = await findCachedHeadlessShell();
    if (cachedShell) {
      try {
        return await chromium.launch({
          headless: true,
          executablePath: cachedShell,
          args: LAUNCH_ARGS,
        });
      } catch {
        // Fall through to installed Chrome.
      }
    }
  }
  return chromium.launch({ headless: true, args: LAUNCH_ARGS, channel: 'chrome' });
}
