import {
  parseHouseTurns, parseTownDialogueRule, parseTownItem, parseTownLayout, parseTownNpc, parseTownRoomLayout,
  type HouseTurnsTownPack, type RecordedClipsTownPack, type TownPack,
} from '@coqui/contracts';
import {
  checkKeys, freezeJson, isObject, list, nonempty, object, own, parseLanguage, readJson, readOptionalJson,
  relativePath, segment, string, strings, stringMap, type Fields, type ReadText,
} from './read-text';
import { loadTownLifePack, type LoadedTownLifePack } from './town-life-pack';

const DEFAULT_FILES = {
  places: 'places.json',
  items: 'items.json',
  npcs: 'npcs.json',
  dialogueRules: 'dialogue_rules.json',
  numbers: 'numbers.json',
};
type DefaultFile = keyof typeof DEFAULT_FILES;
const FILE_KEYS = [...Object.keys(DEFAULT_FILES), 'signs', 'audioManifest', 'houseTurns', 'castVoices'];

export interface TownAudioEntry {
  readonly clipId: string;
  /** Relative to the pack that supplied the clip. */
  readonly path: string;
  /** Repository-relative audio path. */
  readonly assetPath: string;
  readonly speakerId: string | null;
  readonly voiceId: string | null;
  readonly text: string | null;
  readonly style: string | null;
  readonly recordedVoice: string | null;
  readonly metadata: Fields;
}

export interface TownAudioReport {
  readonly total: number;
  readonly recorded: number;
  readonly skippedIds: readonly string[];
}

export interface LoadedTownPack extends TownPack, RecordedClipsTownPack, HouseTurnsTownPack {
  readonly packCode: string;
  readonly extendsPackCode: string | null;
  readonly inheritanceChain: readonly string[];
  readonly audioManifest: Readonly<Record<string, TownAudioEntry>>;
  readonly audioReport: TownAudioReport;
  readonly castVoices: Fields | null;
  readonly life?: LoadedTownLifePack;
}

interface Manifest {
  readonly code: string;
  readonly parent: string | null;
  /** Set townLife: true in this pack's manifest.json to load its town_life.json and fact_dictionary.json. */
  readonly townLife: boolean;
  readonly language: Fields;
  readonly files: Fields;
  readonly rooms: readonly string[];
  readonly signs: Fields;
}

function optionalString(value: unknown, path: string): string | null {
  return value === undefined || value === null ? null : string(value, path);
}

function patchFields(base: Fields, overlay: Fields, removeNull = false): Fields {
  const fields = Object.entries({ ...base, ...overlay });
  return Object.fromEntries(removeNull ? fields.filter(([, value]) => value !== null) : fields);
}

function mergeFields(base: Fields, overlay: Fields, nested: readonly string[], removeNull = false): Fields {
  return Object.fromEntries(Object.entries({ ...base, ...overlay }).map(([key, value]) => {
    const previous = own(base, key);
    return [key, nested.includes(key) && isObject(value)
      ? patchFields(isObject(previous) ? previous : {}, value, removeNull)
      : value];
  }));
}

function keyed(value: unknown, path: string): Map<string, Fields> {
  const result = new Map<string, Fields>();
  for (const entry of list(value, path)) {
    const fields = object(entry, path);
    const id = nonempty(fields['id'], `${path}.id`);
    if (result.has(id)) throw new TypeError(`${path} has duplicate ID ${id}`);
    result.set(id, fields);
  }
  return result;
}

function mergeKeyed(
  target: Map<string, Fields>,
  incoming: ReadonlyMap<string, Fields>,
  merge: (base: Fields, overlay: Fields) => Fields = (base, overlay) => patchFields(base, overlay),
): void {
  for (const [id, overlay] of incoming) target.set(id, merge(target.get(id) ?? {}, overlay));
}

const ROOM_LISTS = ['touchAreas', 'signAnchors', 'dynamicOverlays', 'doorways'];

function mergeRoom(base: Fields, overlay: Fields): Fields {
  const room = { ...mergeFields(base, overlay, ['spots']) };
  for (const key of ROOM_LISTS) {
    if (!Object.hasOwn(overlay, key)) continue;
    const entries = keyed(own(base, key) ?? [], `room.${key}`);
    mergeKeyed(entries, keyed(overlay[key], `room.${key}`));
    room[key] = [...entries.values()];
  }
  return room;
}

interface AudioSource {
  readonly packCode: string;
  readonly data: Fields;
}

function mergeAudio(target: Map<string, AudioSource>, value: unknown, code: string): void {
  const manifest = object(value, 'audioManifest');
  if (manifest['schemaVersion'] !== 1) throw new TypeError('Unsupported Town audio manifest schema');
  for (const [id, entry] of Object.entries(object(manifest['clips'], 'audioManifest.clips'))) {
    segment(id, 'Town audio clip ID');
    const overlay = object(entry, `audioManifest.clips.${id}`);
    const previous = target.get(id);
    const moved = Object.hasOwn(overlay, 'path');
    const changedText = Object.hasOwn(overlay, 'text') && overlay['text'] !== previous?.data['text'];
    const merged = { ...previous?.data, ...overlay };
    if ((moved || changedText) && !Object.hasOwn(overlay, 'recordedVoice')) delete merged['recordedVoice'];
    if ((moved || changedText) && !Object.hasOwn(overlay, 'metadata')) delete merged['metadata'];
    target.set(id, { packCode: moved ? code : previous?.packCode ?? code, data: merged });
  }
}

function parseAudio(source: AudioSource, clipId: string): TownAudioEntry {
  const { data, packCode } = source;
  const where = `audioManifest.clips.${clipId}`;
  const path = relativePath(data['path'], `${where}.path`);
  if (!path.startsWith('audio/') || !path.endsWith('.mp3')) throw new TypeError(`${where}.path must reference Town audio`);
  const recordedVoice = optionalString(data['recordedVoice'], `${where}.recordedVoice`);
  const metadata = object(data['metadata'] ?? {}, `${where}.metadata`);
  return {
    clipId, path, assetPath: `content/town/${packCode}/${path}`, recordedVoice,
    speakerId: optionalString(data['speakerId'], `${where}.speakerId`),
    voiceId: optionalString(data['voiceId'], `${where}.voiceId`),
    text: optionalString(data['text'], `${where}.text`),
    style: optionalString(data['style'], `${where}.style`),
    metadata: {
      ...metadata,
      ...(recordedVoice?.trim() ? {
        recordedVoice,
        recorded: metadata['recorded'] !== false,
      } : {}),
    },
  };
}

function counts(value: Fields): LoadedTownPack['countWords'] {
  return Object.fromEntries(Object.entries(value).map(([key, forms]) => {
    const count = Number(key);
    if (!Number.isSafeInteger(count) || count < 1 || String(count) !== key) {
      throw new TypeError(`Invalid countWords key ${key}`);
    }
    return [count, stringMap(forms, `countWords.${key}`)];
  }));
}

function validateLinks(pack: LoadedTownPack): void {
  const { layout, rooms, items, signs, audioManifest } = pack;
  const nodes = new Set(layout.nodes.map((node) => node.id));
  const buildings = new Set(layout.buildings.map((building) => building.id));
  const requireLink = (present: boolean, source: string, target: string): void => {
    if (!present) throw new TypeError(`Town ${source} references unknown ${target}`);
  };
  for (const street of layout.streets) {
    for (const id of [street.fromNodeId, street.toNodeId]) {
      requireLink(nodes.has(id), `street ${street.id}`, `node ${id}`);
    }
  }
  for (const building of layout.buildings) {
    requireLink(nodes.has(building.nodeId), `building ${building.id}`, `node ${building.nodeId}`);
    const room = own(rooms, building.entryRoomId);
    requireLink(room?.buildingId === building.id, `building ${building.id}`, `entry room ${building.entryRoomId}`);
  }
  for (const room of Object.values(rooms)) {
    requireLink(buildings.has(room.buildingId), `room ${room.id}`, `building ${room.buildingId}`);
    for (const doorway of room.doorways) {
      if (doorway.targetRoomId !== null) {
        requireLink(Object.hasOwn(rooms, doorway.targetRoomId), `doorway ${doorway.id}`, `room ${doorway.targetRoomId}`);
      }
    }
    for (const area of room.touchAreas) {
      if (area.itemId !== null) requireLink(Object.hasOwn(items, area.itemId), `touch area ${area.id}`, `item ${area.itemId}`);
    }
    for (const sign of room.signAnchors) {
      requireLink(Object.hasOwn(signs, sign.textKey), `sign ${sign.id}`, `text ${sign.textKey}`);
    }
  }
  for (const rule of pack.dialogueRules) {
    if (rule.clipId !== null) {
      requireLink(Object.hasOwn(audioManifest, rule.clipId), `dialogue ${rule.id}`, `audio ${rule.clipId}`);
    }
    const id = rule.criteria['itemId'];
    if (typeof id === 'string') requireLink(Object.hasOwn(items, id), `dialogue ${rule.id}`, `item ${id}`);
  }
}

export class TownPackLoader {
  readonly #read: ReadText;

  constructor(readText: ReadText) {
    this.#read = readText;
  }

  async load(code: string): Promise<LoadedTownPack> {
    const layers = await this.#manifests(code);
    const items = new Map<string, Fields>();
    const npcs = new Map<string, Fields>();
    const rooms = new Map<string, Fields>();
    const rules = new Map<string, Fields>();
    const nodes = new Map<string, Fields>();
    const streets = new Map<string, Fields>();
    const buildings = new Map<string, Fields>();
    const audio = new Map<string, AudioSource>();
    let language: Fields = {};
    let signs: Fields = {};
    let countWords: Fields = {};
    let digitWords: Fields = {};
    let houseTurns: LoadedTownPack['houseTurns'] = null;
    let castVoices: Fields | null = null;
    let selectedAudioManifest: Fields | undefined;

    for (const manifest of layers) {
      const base = manifest.parent === null;
      const required = (field: DefaultFile) => this.#file(manifest, field, DEFAULT_FILES[field], base);
      const [itemFile, npcFile, ruleFile, places, numbers, fileSigns, audioManifest, turns, voices, ...roomFiles] =
        await Promise.all([
          required('items'), required('npcs'), required('dialogueRules'), required('places'), required('numbers'),
          this.#file(manifest, 'signs'), this.#file(manifest, 'audioManifest'),
          this.#file(manifest, 'houseTurns'), this.#file(manifest, 'castVoices'),
          ...manifest.rooms.map((path) => this.#readObject(manifest.code, path)),
        ]);

      language = mergeFields(language, manifest.language, ['micWords', 'tabNames', 'a11yWords']);
      if (itemFile !== undefined) mergeKeyed(items, keyed(itemFile['items'], 'items'), (a, b) => mergeFields(a, b, ['forms'], true));
      if (npcFile !== undefined) mergeKeyed(npcs, keyed(npcFile['npcs'], 'npcs'), (a, b) => mergeFields(a, b, ['appearance']));
      if (ruleFile !== undefined) mergeKeyed(rules, keyed(ruleFile['rules'], 'dialogue rules'), (a, b) => mergeFields(a, b, ['criteria'], true));
      if (places !== undefined) {
        for (const [key, target] of [['nodes', nodes], ['streets', streets], ['buildings', buildings]] as const) {
          mergeKeyed(target, keyed(places[key] ?? [], `places.${key}`));
        }
      }
      const roomLayer = keyed(roomFiles, 'rooms');
      mergeKeyed(rooms, roomLayer, mergeRoom);

      if (numbers !== undefined) {
        const formsByCount = object(numbers['countWords'] ?? {}, 'numbers.countWords');
        countWords = Object.fromEntries(Object.entries(
          mergeFields(countWords, formsByCount, Object.keys(formsByCount), true),
        ).filter(([, value]) => value !== null));
        digitWords = patchFields(digitWords, object(numbers['digitWords'] ?? {}, 'numbers.digitWords'), true);
      }
      signs = patchFields(signs, manifest.signs, true);
      signs = patchFields(signs, object(places?.['signs'] ?? {}, 'places.signs'), true);
      signs = patchFields(signs, fileSigns ?? {}, true);
      if (manifest.code === code) selectedAudioManifest = audioManifest;
      if (audioManifest !== undefined) mergeAudio(audio, audioManifest, manifest.code);
      if (turns !== undefined) houseTurns = parseHouseTurns(turns);
      castVoices = voices ?? castVoices;
    }

    const entries = [...audio].map(([id, entry]) => [id, parseAudio(entry, id)] as const);
    const recordedClipIds = new Set<string>();
    const skippedIds: string[] = [];
    for (const [id, entry] of entries) {
      if (entry.metadata['recorded'] === true) recordedClipIds.add(id);
      else skippedIds.push(id);
    }
    const selectedLanguage = parseLanguage(language, 'Town language');
    const selected = layers.at(-1);
    let life: LoadedTownLifePack | undefined;
    if (selected?.townLife === true) {
      life = await loadTownLifePack(this.#read, code, selectedLanguage.code, selectedAudioManifest);
      if (life === undefined) {
        throw new TypeError(
          `Town pack "${code}" enables townLife but is missing content/town/${code}/town_life.json ` +
          `and content/town/${code}/fact_dictionary.json`,
        );
      }
    }
    const pack: LoadedTownPack = {
      packCode: code, extendsPackCode: selected?.parent ?? null,
      inheritanceChain: layers.map((layer) => layer.code), houseTurns, castVoices,
      language: selectedLanguage,
      ...(life === undefined ? {} : { life }),
      items: Object.fromEntries([...items].map(([id, value]) => [id, parseTownItem(value)])),
      npcs: Object.fromEntries([...npcs].map(([id, value]) => [id, parseTownNpc(value)])),
      rooms: Object.fromEntries([...rooms].map(([id, value]) => [id, parseTownRoomLayout(value)])),
      layout: parseTownLayout({ nodes: [...nodes.values()], streets: [...streets.values()], buildings: [...buildings.values()] }),
      dialogueRules: [...rules.values()].map(parseTownDialogueRule),
      signs: stringMap(signs, 'Town signs'), countWords: counts(countWords),
      digitWords: stringMap(digitWords, 'Town digit words'),
      audioManifest: Object.fromEntries(entries), recordedClipIds,
      audioReport: { total: entries.length, recorded: recordedClipIds.size, skippedIds },
    };
    validateLinks(pack);
    return freezeJson(pack);
  }

  async #manifests(code: string): Promise<readonly Manifest[]> {
    const seen = new Set<string>();
    const layers: Manifest[] = [];
    let next: string | null = segment(code, 'Town pack code');
    while (next !== null) {
      if (seen.has(next)) throw new TypeError(`Circular Town extends involving ${next}`);
      if (seen.size >= 8) throw new TypeError('Town extends depth exceeds 8');
      seen.add(next);
      const data = await this.#readObject(next, 'manifest.json');
      if ((data['schemaVersion'] ?? 1) !== 1 || (data['packCode'] ?? next) !== next) {
        throw new TypeError(`Invalid manifest for Town pack ${next}`);
      }
      const townLife = own(data, 'townLife');
      if (Object.hasOwn(data, 'townLife') && typeof townLife !== 'boolean') {
        throw new TypeError(`content/town/${next}/manifest.json.townLife must be a boolean`);
      }
      const rawParent: unknown = data['extends'];
      const parent: string | null = rawParent == null ? null : segment(rawParent, 'Town manifest extends');
      const files = object(data['files'] ?? {}, 'Town manifest files');
      checkKeys(files, FILE_KEYS, 'Town manifest files');
      for (const value of Object.values(files)) relativePath(value, 'Town manifest file');
      const rooms = strings(data['rooms'] ?? [], 'Town manifest rooms').map((entry) => {
        const path = relativePath(entry, 'Town room path');
        if (!path.includes('/') && !path.endsWith('.json')) return `rooms/${path}.json`;
        if (!/^rooms\/[A-Za-z0-9][A-Za-z0-9._-]*\.json$/u.test(path)) {
          throw new TypeError(`Invalid Town room path: ${path}`);
        }
        return path;
      });
      layers.unshift({
        code: next, parent, files, townLife: townLife === true,
        language: object(data['language'] ?? {}, 'Town manifest language'),
        signs: object(data['signs'] ?? {}, 'Town manifest signs'),
        rooms,
      });
      next = parent;
    }
    return layers;
  }

  async #readObject(code: string, path: string): Promise<Fields> {
    const full = `content/town/${code}/${path}`;
    return object(await readJson(this.#read, full), full);
  }

  async #file(manifest: Manifest, key: string, fallback?: string, required = false): Promise<Fields | undefined> {
    const declared = own(manifest.files, key);
    if (declared !== undefined) return this.#readObject(manifest.code, string(declared, key));
    if (fallback === undefined) return undefined;
    if (required) return this.#readObject(manifest.code, fallback);
    const path = `content/town/${manifest.code}/${fallback}`;
    const value = await readOptionalJson(this.#read, path);
    return value === undefined ? undefined : object(value, path);
  }
}
