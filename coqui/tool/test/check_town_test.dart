import 'dart:io';

import 'package:test/test.dart';

void main() {
  final module = File('tool/check_town.mjs').absolute.uri;
  const fixture = r'''
import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
const { nocheTabBar, townBar, watchTownStartup } = await import(process.argv[1]);
const W = 390;
const H = 844;
const tabList = { text: 'Tabs', role: 'tablist', selected: '', x: 195, y: 792, w: 358, h: 88 };
const labels = ['Biblioteca', 'Palabras', 'Pueblo', 'Hablar', 'Yo'];
const tabs = [
  { text: 'Biblioteca', role: 'tab', selected: 'false', x: 55, y: 804, w: 68, h: 64 },
  { text: 'Palabras', role: 'tab', selected: 'false', x: 125, y: 804, w: 68, h: 64 },
  { text: 'Pueblo', role: 'tab', selected: 'true', x: 195, y: 792, w: 72, h: 88 },
  { text: 'Hablar', role: 'tab', selected: 'false', x: 265, y: 804, w: 68, h: 64 },
  { text: 'Yo', role: 'tab', selected: 'false', x: 335, y: 804, w: 68, h: 64 },
];
const langPill = {
  text: 'Spanish, level A1. Change language.',
  role: 'button',
  selected: '',
  x: 96,
  y: 40,
  w: 160,
  h: 48,
};
const townSemantics = [tabList, ...tabs, langPill];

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
  return openPart(page, tabs[0]);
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

  test('Town home accepts bottom Noche tab bar and Noche language pill in visual order', () {
    runNode(r'''
const bodyButton = { text: 'Continue', role: 'button', selected: '', x: 130, y: 200, w: 50, h: 40 };
const streakChip = { text: '3', role: '', selected: '', x: 320, y: 40, w: 48, h: 32 };
const nonTab = { text: 'Pueblo', role: '', selected: '', x: 195, y: 120, w: 80, h: 24 };
assert.deepEqual(
  townBar('#/town', [...townSemantics].reverse().concat(bodyButton, streakChip, nonTab), W, H).map((n) => n.text),
  labels,
);
''');
  });

  test('Town rejects wrong routes even with valid semantics', () {
    runNode(r'''
for (const hash of ['', '#/tab/map', '#/town?pack=es', '#/no-es-nada']) {
  assert.throws(() => townBar(hash, townSemantics, W, H), /expected #\/town/);
}
''');
  });

  test('Town rejects missing, top-positioned, reordered, hidden, extra, off-centre, or wrongly selected tabs', () {
    runNode(r'''
const missingTablist = [...tabs, langPill];
const topTablist = [{ ...tabList, y: 40 }, ...tabs, langPill];
const topTab = [tabList, ...tabs.slice(0, -1), { ...tabs.at(-1), y: 40 }, langPill];
const reordered = [
  tabList,
  ...tabs.map((n, i) => (i === 0 ? { ...n, x: 125 } : i === 1 ? { ...n, x: 55 } : n)),
  langPill,
];
const missingTab = [tabList, ...tabs.slice(0, -1), langPill];
const hiddenTab = [tabList, ...tabs.slice(0, -1), { ...tabs.at(-1), h: 0 }, langPill];
const extraInBar = [
  tabList,
  ...tabs,
  { text: 'Repaso', role: 'tab', selected: 'false', x: 360, y: 804, w: 40, h: 64 },
  langPill,
];
const strayTabOutside = [
  ...townSemantics,
  { text: 'Videos', role: 'tab', selected: 'false', x: 195, y: 300, w: 80, h: 40 },
];
const offCentrePueblo = [
  tabList,
  ...tabs.map((n, i) => (i === 2 ? { ...n, x: 205 } : n)),
  langPill,
];
const noneSelected = [tabList, ...tabs.map((n) => ({ ...n, selected: 'false' })), langPill];
const yoSelected = [
  tabList,
  ...tabs.map((n) => ({ ...n, selected: n.text === 'Yo' ? 'true' : 'false' })),
  langPill,
];
const twoSelected = [
  tabList,
  ...tabs.map((n) => ({ ...n, selected: n.text === 'Pueblo' || n.text === 'Yo' ? 'true' : 'false' })),
  langPill,
];

for (const invalid of [
  missingTablist,
  topTablist,
  topTab,
  reordered,
  missingTab,
  hiddenTab,
  extraInBar,
  strayTabOutside,
  offCentrePueblo,
  noneSelected,
  yoSelected,
  twoSelected,
]) {
  assert.throws(() => townBar('#/town', invalid, W, H));
}
''');
  });

  test('Town requires Noche language pill and rejects old language button or removed top-bar buttons', () {
    runNode(r'''
const missingPill = [tabList, ...tabs];
const oldLangOnly = [
  tabList,
  ...tabs,
  { text: 'Language: Spanish', role: 'button', selected: '', x: 96, y: 40, w: 160, h: 48 },
];
const oldLangAlongside = [
  ...townSemantics,
  { text: 'Language: Spanish', role: 'button', selected: '', x: 260, y: 40, w: 120, h: 48 },
];
const wrongLanguage = [
  tabList,
  ...tabs,
  { ...langPill, text: 'French, level A1. Change language.' },
];
const hiddenPill = [tabList, ...tabs, { ...langPill, h: 0 }];
const duplicatePill = [...townSemantics, { ...langPill, x: 260 }];
const removedBiblioteca = [
  ...townSemantics,
  { text: 'Biblioteca', role: 'button', selected: '', x: 200, y: 28, w: 60, h: 40 },
];
const removedRepaso = [
  ...townSemantics,
  { text: 'Repaso', role: 'button', selected: '', x: 260, y: 28, w: 60, h: 40 },
];
const removedVideos = [
  ...townSemantics,
  { text: 'Videos', role: 'button', selected: '', x: 320, y: 28, w: 60, h: 40 },
];

for (const invalid of [
  missingPill,
  oldLangOnly,
  oldLangAlongside,
  wrongLanguage,
  hiddenPill,
  duplicatePill,
  removedBiblioteca,
  removedRepaso,
  removedVideos,
]) {
  assert.throws(() => townBar('#/town', invalid, W, H));
}
''');
  });

  test('nocheTabBar accepts another selected tab and ignores upper-screen Skill tablist', () {
    runNode(r'''
const palabrasSelected = tabs.map((n) => ({
  ...n,
  selected: n.text === 'Palabras' ? 'true' : 'false',
}));
const skillTablist = { text: 'Skill', role: 'tablist', selected: '', x: 195, y: 300, w: 300, h: 48 };
const listeningTab = { text: 'Listening', role: 'tab', selected: 'true', x: 120, y: 300, w: 120, h: 40 };
const speakingTab = { text: 'Speaking', role: 'tab', selected: 'false', x: 270, y: 300, w: 120, h: 40 };
const res = nocheTabBar(
  [skillTablist, listeningTab, speakingTab, tabList, ...palabrasSelected],
  W,
  H,
  'Palabras',
);
assert.deepEqual(res.map((n) => n.text), labels);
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
