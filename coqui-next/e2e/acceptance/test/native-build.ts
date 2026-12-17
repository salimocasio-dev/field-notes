import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { stat, symlink, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { app, build, repo, withScratch, workspace } from './host.ts';

const [platform, ...extra] = process.argv.slice(2);
assert(extra.length === 0 && (platform === 'android' || platform === 'ios'),
  'Usage: pnpm --filter @coqui/acceptance test:native android|ios');

const releaseEnv = [
  'COQUI_ANDROID_STORE_FILE', 'COQUI_ANDROID_STORE_PASSWORD',
  'COQUI_ANDROID_KEY_ALIAS', 'COQUI_ANDROID_KEY_PASSWORD',
];
const env = Object.fromEntries(Object.entries(process.env).filter(([name]) => !releaseEnv.includes(name)));

function run(command: string, args: string[], cwd: string): void {
  execFileSync(command, args, { cwd, env, stdio: 'inherit' });
}

await withScratch(async (directory) => {
  // Archive only committed host sources. A local key.properties, local.properties,
  // derived data, release keys, and edits from a different session cannot leak in.
  const archive = join(directory, 'host.tar');
  execFileSync('git', [
    'archive', '--format=tar', '--output', archive, 'HEAD',
    'coqui/app/android/debug.keystore',
    'coqui-next/apps/coqui/android', 'coqui-next/apps/coqui/ios',
    'coqui-next/apps/coqui/capacitor.config.ts', 'coqui-next/apps/coqui/package.json',
    'coqui-next/apps/coqui/tool/prepare-native.mjs',
  ], { cwd: repo });
  const unpack = spawnSync('tar', ['-xf', archive, '-C', directory], { encoding: 'utf8' });
  assert.equal(unpack.status, 0, unpack.stderr);
  const copy = join(directory, 'coqui-next/apps/coqui');
  const dist = join(copy, 'dist');
  build(dist, process.env['COQUI_STARTER_PACK_DIR']);
  await symlink(join(workspace, 'node_modules'), join(directory, 'coqui-next/node_modules'), 'dir');
  await symlink(join(app, 'node_modules'), join(copy, 'node_modules'), 'dir');
  const cap = join(app, 'node_modules/@capacitor/cli/bin/capacitor');
  if (platform === 'ios') {
    run(process.execPath, [cap, 'sync', 'ios'], copy);
    run('xcodebuild', [
      '-project', 'ios/App/App.xcodeproj', '-scheme', 'App', '-sdk', 'iphonesimulator',
      '-destination', 'generic/platform=iOS Simulator', '-derivedDataPath', join(directory, 'derived'),
      '-clonedSourcePackagesDirPath', join(directory, 'spm'), 'CODE_SIGNING_ALLOWED=NO', 'build',
    ], copy);
    return;
  }

  run(process.execPath, ['tool/prepare-native.mjs'], copy);
  run(process.execPath, [cap, 'sync', 'android'], copy);
  const android = join(copy, 'android');
  const gradlew = join(android, 'gradlew');
  const initFile = join(directory, 'acceptance.gradle');
  await writeFile(initFile, `
gradle.beforeProject { p ->
    p.layout.buildDirectory.set(new File(gradle.startParameter.currentDir, "smoke-build/" + p.name))
    p.pluginManager.withPlugin('com.android.library') {
        p.androidComponents.finalizeDsl { android ->
            android.buildTypes.create('acceptance') {
                initWith(android.buildTypes.release)
            }
        }
    }
    if (p.path == ':app') {
        p.pluginManager.withPlugin('com.android.application') {
            p.androidComponents.finalizeDsl { android ->
                android.buildTypes.create('acceptance') {
                    initWith(android.buildTypes.release)
                    signingConfig = null
                }
            }
        }
    }
}
`);
  const gradle = ['--no-daemon', '--console=plain', '--init-script', initFile];
  run(gradlew, [...gradle, ':app:assembleDebug', ':app:assembleAcceptance'], android);
  const outputs = join(android, 'smoke-build/app/outputs');
  const mapping = join(outputs, 'mapping/acceptance/mapping.txt');
  assert((await stat(mapping)).size > 0, 'Expected R8 mapping for the unsigned acceptance APK');
  const denied = spawnSync(gradlew, [...gradle, ':app:assembleRelease', '--dry-run'], {
    cwd: android, env, encoding: 'utf8',
  });
  assert.equal(denied.status, 1, denied.error?.message);
  assert.match(denied.stdout + denied.stderr, /Android release signing is not configured/u);
  console.log('Android debug and unsigned release-derived R8 builds passed. Production release guard refused unsigned assembleRelease.');
});
