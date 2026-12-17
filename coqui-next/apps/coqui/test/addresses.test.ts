import { stageExamRoute } from '@coqui/contracts';
import { describe, expect, it } from 'vitest';

import { addressOf, requestedPack, routeOf } from '../src/nav/addresses.ts';
import { HOME_ROUTE, tabRoute, type ShellRoute } from '../src/nav/routes.ts';

const BOTH_WAYS: readonly (readonly [string, ShellRoute])[] = [
  ['/town', HOME_ROUTE],
  ['/tab/library', tabRoute('library')],
  ['/tab/words', tabRoute('words')],
  ['/tab/speak', tabRoute('speak')],
  ['/tab/me', tabRoute('me')],
  ['/repaso', { type: 'reviewRoute', practice: false }],
  ['/repaso?practica=1', { type: 'reviewRoute', practice: true }],
  ['/nivel', { type: 'levelCheckRoute' }],
  ['/libro/el-jarro', { type: 'bookRoute', id: 'el-jarro' }],
  ['/llamada/bakery', { type: 'callRoute', placeId: 'bakery', callId: null }],
  ['/llamada/bakery?call=a_1', { type: 'callRoute', placeId: 'bakery', callId: 'a_1' }],
  ['/prueba-voz', { type: 'voiceTestRoute' }],
  ['/idiomas', { type: 'languagesRoute' }],
  ['/planes', { type: 'plansRoute' }],
  ['/importar', { type: 'importRoute' }],
  ['/agregar', { type: 'addWordRoute' }],
  ['/examen/a1', stageExamRoute('a1')],
  ['/examen/a2', stageExamRoute('a2')],
  ['/examen/c2', stageExamRoute('c2')],
  ['/videos', { type: 'videosRoute' }],
  ['/playlist/easy-spanish', { type: 'playlistRoute', playlistId: 'easy-spanish' }],
  ['/video/dQw4w9WgXcQ', { type: 'videoRoute', videoId: 'dQw4w9WgXcQ', playlistId: null }],
  [
    '/video/dQw4w9WgXcQ?list=easy-spanish',
    { type: 'videoRoute', videoId: 'dQw4w9WgXcQ', playlistId: 'easy-spanish' },
  ],
];

describe('addresses', () => {
  it.each(BOTH_WAYS)('%s goes both ways', (address, route) => {
    expect(addressOf(route)).toBe(address);
    expect(routeOf(`#${address}`)).toEqual(route);
  });

  it('gives the screens without an address of their own the Town', () => {
    expect(addressOf(tabRoute('map'))).toBe('/town');
    expect(addressOf({ type: 'storyRoute', id: 'a', listen: true })).toBe('/town');
    expect(addressOf({ type: 'placeRoute', placeId: 'bakery' })).toBe('/town');
  });

  it('reads the Town with a pack, and the map tab, as home', () => {
    expect(routeOf('#/town?pack=fr')).toEqual(HOME_ROUTE);
    expect(routeOf('#/tab/map')).toEqual(HOME_ROUTE);
    expect(requestedPack('#/town?pack=fr')).toBe('fr');
    expect(requestedPack('#/town')).toBeNull();
    expect(requestedPack('#/videos?pack=fr')).toBeNull();
  });

  it.each([
    '',
    '#/',
    '#/tab/town',
    '#/tab/nothing',
    '#/town/x',
    '#/libro/El',
    '#/libro/a/b',
    '#/llamada/bakery?call=',
    '#/llamada/bakery?call=a&call=b',
    '#/video/short',
    '#/video/dQw4w9WgXcQ?list=No',
    '#/video/dQw4w9WgXcQ?list=a&list=b',
    '#/playlist/NO',
    '#/cuento/a',
    '#/lugar/a',
    '#/examen/A1',
    '#/examen/zz',
    '#/examen/a1/x',
    '#/examen',
    '#/%E0%A4%A',
  ])('%s names no route', (address) => {
    expect(routeOf(address)).toBeNull();
  });
});
