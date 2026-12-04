import 'dart:io';

import 'package:test/test.dart';

void main() {
  final module = File('tool/check_town.mjs').absolute.uri;
  const fixture = r'''
import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
const { townBar, watchTownStartup } = await import(process.argv[1]);
const labels = ['Language: Spanish', 'Biblioteca', 'Palabras', 'Repaso', 'Hablar', 'Videos', 'Yo'];
const buttons = labels.map((text, i) => ({text, role: 'button', x: 24 + i * 55, y: 28, w: 48, h: 55}));

// Run the startup guard with the events Playwright delivers to each checker.
function startup({ beforeNavigation = [], beforePointer = [], afterPointer = [] } = {}) {
  const context = new EventEmitter();
  const page = new EventEmitter();
  const request = (path) => context.emit('request', {url: () => 'http://127.0.0.1:1234' + path});
  globalThis.window = new EventTarget();

  page.evaluate = (callback, marker) => callback(marker);
  page.waitForEvent = (name, {predicate}) => new Promise((resolve) => {
    page.on(name, (message) => {
      if (predicate(message)) resolve(message);
    });
  });
  page.mouse = {
    click() {
      for (const path of beforePointer) request(path);
      // Capture the marker from the DOM pointer event without writing it to stdout.
      const debug = console.debug;
      console.debug = (text) => page.emit('console', {type: () => 'debug', text: () => text});
      try {
        window.dispatchEvent(new Event('pointerdown'));
      } finally {
        console.debug = debug;
      }
      for (const path of afterPointer) request(path);
    },
  };

  const openPart = watchTownStartup(context);
  for (const path of beforeNavigation) request(path);
  return openPart(page, buttons[1]);
}
''';

  void runNode(String testBody) {
    final result = Process.runSync('node', [
      '--input-type=module',
      '-e',
      '$fixture\n$testBody',
      module.toString(),
    ]);
    expect(result.exitCode, 0, reason: result.stderr as String);
  }

  test('Town home uses the visible Spanish buttons in visual order', () {
    runNode(r'''
const bodyButton = {text: 'Continue', role: 'button', x: 130, y: 90, w: 50, h: 40};
const nonButton = {text: 'Biblioteca', role: '', x: 100, y: 20, w: 28, h: 20};
assert.deepEqual(
  townBar('#/town', [...buttons].reverse().concat(bodyButton, nonButton), 390).map(n => n.text),
  labels,
);
''');
  });

  test('Town rejects the wrong route even with the right buttons', () {
    runNode(r'''
for (const hash of ['', '#/tab/map', '#/town?pack=es', '#/no-es-nada']) {
  assert.throws(() => townBar(hash, buttons, 390), /expected #\/town/);
}
''');
  });

  test('Town rejects reordered, missing, hidden, and extra controls', () {
    runNode(r'''
const reordered = buttons.map((n, i) => i === 0 ? {...n, x: 79} : i === 1 ? {...n, x: 24} : n);
const wrongLanguage = [{...buttons[0], text: 'Language: French'}, ...buttons.slice(1)];
const hidden = [...buttons.slice(0, -1), {...buttons.at(-1), h: 0}];
const duplicate = [...buttons, {...buttons.at(-1), x: 380}];
for (const invalid of [reordered, wrongLanguage, buttons.slice(1), hidden, duplicate]) {
  assert.throws(() => townBar('#/town', invalid, 390), /Town bar, left to right/);
}
''');
  });

  test('Town permits its pack before input and historia after input', () {
    runNode(r'''
await assert.doesNotReject(startup({
  beforeNavigation: ['/field-notes/app/', '/field-notes/content/town/es/manifest.json'],
  beforePointer: ['/field-notes/app/main.dart.js?hint=/historia/example'],
  afterPointer: ['/field-notes/historia/datos/curso.json'],
}));
''');
  });

  test('historia request start fails even just before pointer down', () {
    runNode(r'''
await assert.rejects(startup({
  beforeNavigation: ['/field-notes/historia/audio/intro.mp3?v=1'],
  beforePointer: ['/historia/datos/curso.json'],
  afterPointer: ['/field-notes/historia/audio/ready.json'],
}), {
  message: 'historia requests before opening a part: http://127.0.0.1:1234/field-notes/historia/audio/intro.mp3?v=1, '
    + 'http://127.0.0.1:1234/historia/datos/curso.json',
});
''');
  });
}
