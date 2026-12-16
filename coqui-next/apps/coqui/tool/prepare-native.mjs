// Run before `cap sync`. It makes the two things a fresh checkout does not have:
//
// 1. node_modules/@coqui/platform. Capacitor looks for a plugin package there, and this app lists
//    no dependencies yet, so pnpm does not put one. (Goes away with a workspace dependency.)
// 2. The Gradle wrapper, taken from the pinned @capacitor/cli. As for the Flutter host, the
//    wrapper is not committed.
import { execFileSync } from 'node:child_process';
import { chmodSync, existsSync, lstatSync, mkdirSync, symlinkSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, join, relative } from 'node:path';

const app = join(import.meta.dirname, '..');

const platform = join(app, '../../packages/core/platform');
const link = join(app, 'node_modules/@coqui/platform');
if (!existsSync(join(link, 'package.json'))) {
  if (lstatSync(link, { throwIfNoEntry: false }) !== undefined) {
    throw new Error(`${link} exists and is not the platform package: remove it and run this again.`);
  }
  mkdirSync(dirname(link), { recursive: true });
  symlinkSync(relative(dirname(link), platform), link, 'junction');
}

const android = join(app, 'android');
const wrapper = ['gradlew', 'gradlew.bat', 'gradle/wrapper/gradle-wrapper.jar'];
if (wrapper.some((file) => !existsSync(join(android, file)))) {
  const cli = createRequire(import.meta.url).resolve('@capacitor/cli/package.json');
  const template = join(dirname(cli), 'assets/android-template.tar.gz');
  execFileSync('tar', ['-xzf', template, '-C', android, ...wrapper]);
  chmodSync(join(android, 'gradlew'), 0o755);
}
