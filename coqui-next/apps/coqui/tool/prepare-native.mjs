// Run before `cap sync`. It makes what a fresh checkout does not have: the Gradle wrapper, taken
// from the pinned @capacitor/cli. As for the Flutter host, the wrapper is not committed. Capacitor
// finds its plugins through the app's own `@coqui/platform` dependency.
import { execFileSync } from 'node:child_process';
import { chmodSync, existsSync } from 'node:fs';
import { join } from 'node:path';

const app = join(import.meta.dirname, '..');

const android = join(app, 'android');
const wrapper = ['gradlew', 'gradlew.bat', 'gradle/wrapper/gradle-wrapper.jar'];
if (wrapper.some((file) => !existsSync(join(android, file)))) {
  // The workspace pins the CLI at its root.
  const template = join(app, '../../node_modules/@capacitor/cli/assets/android-template.tar.gz');
  execFileSync('tar', ['-xzf', template, '-C', android, ...wrapper]);
  chmodSync(join(android, 'gradlew'), 0o755);
}
