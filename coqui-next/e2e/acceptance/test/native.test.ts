import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { test } from 'node:test';
import { app, repo } from './host.ts';

const text = (root: string, file: string): string => readFileSync(join(root, file), 'utf8');
const flutter = join(repo, 'coqui/app');
const identifier = 'dev.salimocasio.coqui';

void test('Android host keeps the Flutter app id, shared debug key and unsigned release refusal', () => {
  const next = text(app, 'android/app/build.gradle');
  const old = text(flutter, 'android/app/build.gradle.kts');
  for (const source of [old, next]) {
    assert.equal(/applicationId\s*(?:=\s*)?"([^"]+)"/u.exec(source)?.[1], identifier);
    assert.equal(/namespace\s*=\s*"([^"]+)"/u.exec(source)?.[1], identifier);
    for (const field of ['STORE_FILE', 'STORE_PASSWORD', 'KEY_ALIAS', 'KEY_PASSWORD']) {
      assert(source.includes(`COQUI_ANDROID_${field}`));
    }
    assert.match(source, /key\.properties/u);
    assert.match(source, /whenReady\b[\s\S]+wantsRelease && !hasReleaseSigning[\s\S]+throw (?:new )?GradleException/u);
    assert.match(source, /androiddebugkey/u);
  }
  assert.match(next, /coqui\/app\/android\/debug\.keystore/u);
  assert.match(next, /signingConfig = hasReleaseSigning \? signingConfigs\.release : null/u);
  assert.match(next, /minifyEnabled true/u);
  assert.match(next, /shrinkResources true/u);
  assert.match(next, /proguard-android-optimize\.txt/u);
  assert(readFileSync(join(flutter, 'android/debug.keystore')).length > 0);
  const manifest = text(app, 'android/app/src/main/AndroidManifest.xml') +
    text(repo, 'coqui-next/packages/core/platform/android/src/main/AndroidManifest.xml');
  for (const permission of ['INTERNET', 'RECORD_AUDIO', 'MODIFY_AUDIO_SETTINGS']) {
    assert(manifest.includes(`android.permission.${permission}`));
  }
});

void test('iOS host keeps the Flutter bundle id and deployment target and declares mic/speech permission', () => {
  const next = text(app, 'ios/App/App.xcodeproj/project.pbxproj');
  const old = text(flutter, 'ios/Runner.xcodeproj/project.pbxproj');
  const ids = (source: string): string[] => [...source.matchAll(/PRODUCT_BUNDLE_IDENTIFIER = ([^;]+);/gu)]
    .map((match) => match[1] ?? '').filter((id) => !id.endsWith('.RunnerTests'));
  for (const [source, count] of [[next, 2], [old, 3]] as const) {
    assert.deepEqual(ids(source), Array.from({ length: count }, () => identifier));
    const targets = [...source.matchAll(/IPHONEOS_DEPLOYMENT_TARGET = ([^;]+);/gu)].map((match) => match[1]);
    assert.deepEqual([...new Set(targets)], ['15.0']);
  }
  assert.match(next, /XCLocalSwiftPackageReference/u);
  assert.match(next, /CapApp-SPM/u);
  assert.equal(/appId: '([^']+)'/u.exec(text(app, 'capacitor.config.ts'))?.[1], identifier);
  for (const plist of [text(app, 'ios/App/App/Info.plist'), text(flutter, 'ios/Runner/Info.plist')]) {
    assert.match(plist, /<key>NSMicrophoneUsageDescription<\/key>\s*<string>[^<]+/u);
    assert.match(plist, /<key>NSSpeechRecognitionUsageDescription<\/key>\s*<string>[^<]+/u);
  }
});
