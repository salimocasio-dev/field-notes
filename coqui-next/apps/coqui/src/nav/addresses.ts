import { checkLevelFromStageSlug, stageExamRoute, type AppRoute } from '@coqui/contracts';

import {
  HOME_ROUTE,
  HOME_TAB,
  isTabId,
  MAP_TAB,
  tabRoute,
  type ShellRoute,
} from './routes.ts';

// addresses.dart: every screen has a stable address, after the `#`. The Town is home: anything that
// names no route opens it. A stage exam is `#/examen/<stage>`, the stage in lower case.

export const TOWN_PATH = '/town';

const ID = /^[a-z0-9][a-z0-9-]*$/u;
const CALL_ID = /^[a-z0-9][a-z0-9_-]*$/u;
// video_link.dart
const VIDEO_ID = /^[A-Za-z0-9_-]{11}$/u;
const PLAYLIST_ID = /^[A-Za-z0-9_-]{13,64}$/u;

const isPlaylistId = (id: string): boolean => ID.test(id) || PLAYLIST_ID.test(id);

const withQuery = (path: string, name: string, value: string | null): string =>
  value === null ? path : `${path}?${new URLSearchParams({ [name]: value }).toString()}`;

/** The address of `route` (the part after `#`). */
export function addressOf(route: ShellRoute): string {
  switch (route.type) {
    case 'tabRoute':
      return route.tab === HOME_TAB || route.tab === MAP_TAB ? TOWN_PATH : `/tab/${route.tab}`;
    case 'storyRoute':
    case 'placeRoute':
      return TOWN_PATH;
    case 'reviewRoute':
      return route.practice ? '/repaso?practica=1' : '/repaso';
    case 'levelCheckRoute':
      return '/nivel';
    case 'stageExamRoute':
      return `/examen/${route.stage}`;
    case 'bookRoute':
      return `/libro/${route.id}`;
    case 'callRoute':
      return withQuery(`/llamada/${route.placeId}`, 'call', route.callId);
    case 'voiceTestRoute':
      return '/prueba-voz';
    case 'languagesRoute':
      return '/idiomas';
    case 'plansRoute':
      return '/planes';
    case 'importRoute':
      return '/importar';
    case 'addWordRoute':
      return '/agregar';
    case 'videosRoute':
      return '/videos';
    case 'playlistRoute':
      return `/playlist/${route.playlistId}`;
    case 'videoRoute':
      return withQuery(`/video/${route.videoId}`, 'list', route.playlistId);
  }
}

interface Address {
  readonly segments: readonly string[];
  readonly query: URLSearchParams;
}

function parse(address: string): Address | null {
  const raw = address.replace(/^#/u, '');
  const mark = raw.indexOf('?');
  const path = mark === -1 ? raw : raw.slice(0, mark);
  try {
    return {
      segments: path
        .split('/')
        .filter((part) => part !== '')
        .map((part) => decodeURIComponent(part)),
      query: new URLSearchParams(mark === -1 ? '' : raw.slice(mark + 1)),
    };
  } catch {
    return null;
  }
}

function twoPartRoute(kind: string, id: string, query: URLSearchParams): ShellRoute | null {
  switch (kind) {
    case 'examen': {
      const stage = checkLevelFromStageSlug(id);
      return stage === null ? null : stageExamRoute(stage);
    }
    case 'tab':
      if (id === MAP_TAB) return HOME_ROUTE;
      return isTabId(id) ? tabRoute(id) : null;
    case 'libro':
      return ID.test(id) ? { type: 'bookRoute', id } : null;
    case 'llamada': {
      if (!ID.test(id)) return null;
      const calls = query.getAll('call');
      const [callId] = calls;
      if (callId === undefined) return { type: 'callRoute', placeId: id, callId: null };
      return calls.length === 1 && CALL_ID.test(callId)
        ? { type: 'callRoute', placeId: id, callId }
        : null;
    }
    case 'video': {
      if (!VIDEO_ID.test(id)) return null;
      const lists = query.getAll('list');
      const [list] = lists;
      if (list === undefined) return { type: 'videoRoute', videoId: id, playlistId: null };
      return lists.length === 1 && isPlaylistId(list)
        ? { type: 'videoRoute', videoId: id, playlistId: list }
        : null;
    }
    case 'playlist':
      return isPlaylistId(id) ? { type: 'playlistRoute', playlistId: id } : null;
    default:
      return null;
  }
}

function onePartRoute(name: string, query: URLSearchParams): AppRoute | null {
  switch (name) {
    case 'repaso':
      return { type: 'reviewRoute', practice: query.getAll('practica').at(-1) === '1' };
    case 'nivel':
      return { type: 'levelCheckRoute' };
    case 'prueba-voz':
      return { type: 'voiceTestRoute' };
    case 'idiomas':
      return { type: 'languagesRoute' };
    case 'planes':
      return { type: 'plansRoute' };
    case 'importar':
      return { type: 'importRoute' };
    case 'agregar':
      return { type: 'addWordRoute' };
    case 'videos':
      return { type: 'videosRoute' };
    case 'town':
      return HOME_ROUTE;
    default:
      return null;
  }
}

/** The route an address names, or null when it names none. */
export function routeOf(address: string): ShellRoute | null {
  const parsed = parse(address);
  if (parsed === null) return null;
  const [first, second, ...rest] = parsed.segments;
  if (first === undefined || rest.length > 0) return null;
  return second === undefined
    ? onePartRoute(first, parsed.query)
    : twoPartRoute(first, second, parsed.query);
}

/** The pack `#/town?pack=…` asks for; null for every other address. */
export function requestedPack(address: string): string | null {
  const parsed = parse(address);
  return parsed !== null && parsed.segments.join('/') === 'town'
    ? parsed.query.get('pack')
    : null;
}
