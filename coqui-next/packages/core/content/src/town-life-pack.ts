import {
  STORYLET_KINDS, TOWN_LIFE_CATALOG_VERSION, validateFactDictionary, validateTownLifeCatalog,
  type FactDefinition, type FactDictionary, type FactUtterance, type JurisdictionPrior,
  type StoryCondition, type StoryLine, type Storylet, type TownLifeCatalog,
} from '@coqui/contracts';
import {
  checkKeys, freezeJson, list, nonempty, object, own, readOptionalJson, relativePath, segment,
  type Fields, type ReadText,
} from './read-text';

export interface LoadedTownLifePack {
  readonly catalog: TownLifeCatalog;
  readonly dictionary: FactDictionary;
}

function fields(value: unknown, keys: readonly string[], path: string): Fields {
  const row = object(value, path);
  checkKeys(row, keys, path);
  return row;
}

function rows<T>(value: unknown, path: string, parse: (entry: unknown, path: string) => T): readonly T[] {
  return list(value, path).map((entry, index) => parse(entry, `${path}[${String(index)}]`));
}

function number(value: unknown, path: string): number {
  if (typeof value !== 'number') throw new TypeError(`${path} must be a number`);
  return value;
}

function boolean(value: unknown, path: string): boolean {
  if (typeof value !== 'boolean') throw new TypeError(`${path} must be a boolean`);
  return value;
}

function choice<T extends string>(value: unknown, choices: readonly T[], path: string): T {
  const match = choices.find((entry) => entry === value);
  if (match === undefined) throw new TypeError(`${path} must be one of: ${choices.join(', ')}`);
  return match;
}

function header(row: Fields, path: string, code: string) {
  if (own(row, 'version') !== TOWN_LIFE_CATALOG_VERSION) {
    throw new TypeError(`${path}.version must be ${String(TOWN_LIFE_CATALOG_VERSION)}`);
  }
  const locale = nonempty(own(row, 'locale'), `${path}.locale`);
  if (locale !== code) {
    throw new TypeError(`${path}.locale "${locale}" must match selected Town pack "${code}"`);
  }
  return { version: TOWN_LIFE_CATALOG_VERSION, locale };
}

function parsePrior(value: unknown, path: string): JurisdictionPrior {
  const row = fields(value, ['actorIds', 'value'], path);
  return {
    actorIds: rows(own(row, 'actorIds'), `${path}.actorIds`, nonempty),
    value: nonempty(own(row, 'value'), `${path}.value`),
  };
}

function parseFact(value: unknown, path: string): FactDefinition {
  const row = fields(value, ['id', 'exclusive', 'values', 'ttlDays', 'priors'], path);
  const ttl = own(row, 'ttlDays');
  return {
    id: nonempty(own(row, 'id'), `${path}.id`),
    exclusive: boolean(own(row, 'exclusive'), `${path}.exclusive`),
    values: rows(own(row, 'values'), `${path}.values`, nonempty),
    ttlDays: ttl === null ? null : number(ttl, `${path}.ttlDays`),
    priors: rows(own(row, 'priors'), `${path}.priors`, parsePrior),
  };
}

function parseCondition(value: unknown, path: string): StoryCondition {
  const row = fields(value, ['actorId', 'factId', 'value'], path);
  return {
    actorId: nonempty(own(row, 'actorId'), `${path}.actorId`),
    factId: nonempty(own(row, 'factId'), `${path}.factId`),
    value: nonempty(own(row, 'value'), `${path}.value`),
  };
}

function parseUtterance(value: unknown, path: string): FactUtterance {
  const row = object(value, path);
  const act = choice(own(row, 'act'), ['ask', 'tell'], `${path}.act`);
  checkKeys(row, act === 'ask' ? ['act', 'factId'] : ['act', 'factId', 'value'], path);
  const factId = nonempty(own(row, 'factId'), `${path}.factId`);
  return act === 'ask' ? { act, factId } : { act, factId, value: nonempty(own(row, 'value'), `${path}.value`) };
}

function parseLine(value: unknown, path: string): StoryLine {
  const row = fields(value, ['id', 'speakerId', 'clipId', 'caption', 'durationMs', 'utterance', 'onReply'], path);
  const utterance = own(row, 'utterance');
  const reply = own(row, 'onReply');
  return {
    id: nonempty(own(row, 'id'), `${path}.id`),
    speakerId: nonempty(own(row, 'speakerId'), `${path}.speakerId`),
    clipId: nonempty(own(row, 'clipId'), `${path}.clipId`),
    caption: nonempty(own(row, 'caption'), `${path}.caption`),
    durationMs: number(own(row, 'durationMs'), `${path}.durationMs`),
    ...(utterance === undefined ? {} : { utterance: parseUtterance(utterance, `${path}.utterance`) }),
    ...(reply === undefined ? {} : { onReply: nonempty(reply, `${path}.onReply`) }),
  };
}

function parseStorylet(value: unknown, path: string): Storylet {
  const row = fields(value, ['id', 'kind', 'roomIds', 'actorIds', 'requires', 'bucket', 'saliency', 'graded', 'lines'], path);
  return {
    id: nonempty(own(row, 'id'), `${path}.id`),
    kind: choice(own(row, 'kind'), STORYLET_KINDS, `${path}.kind`),
    roomIds: rows(own(row, 'roomIds'), `${path}.roomIds`, nonempty),
    actorIds: rows(own(row, 'actorIds'), `${path}.actorIds`, nonempty),
    requires: rows(own(row, 'requires'), `${path}.requires`, parseCondition),
    bucket: choice(own(row, 'bucket'), ['a', 'b'], `${path}.bucket`),
    saliency: number(own(row, 'saliency'), `${path}.saliency`),
    graded: boolean(own(row, 'graded'), `${path}.graded`),
    lines: rows(own(row, 'lines'), `${path}.lines`, parseLine),
  };
}

function requireValid(problems: readonly string[], path: string): void {
  if (problems.length > 0) throw new TypeError(`${path}: ${problems.join('; ')}`);
}

function validateAudio(catalog: TownLifeCatalog, path: string, languageCode: string, manifest: Fields | undefined): void {
  // Use the selected layer's raw evidence. The merged manifest may have inherited clips or
  // synthesized a recording flag from recordedVoice.
  const audio = manifest ?? {};
  for (const key of ['languageCode', 'dialect']) {
    if (Object.hasOwn(audio, key) && audio[key] !== languageCode) {
      throw new TypeError(`${path}: selected audioManifest.${key} must match Town language "${languageCode}"`);
    }
  }
  const clips = manifest === undefined ? {} : object(own(audio, 'clips'), `${path}: selected audioManifest.clips`);
  for (const storylet of catalog.storylets) {
    for (const line of storylet.lines) {
      const where = `${path}: storylet "${storylet.id}" line "${line.id}" clip "${line.clipId}"`;
      const raw = own(clips, line.clipId);
      if (raw === undefined) throw new TypeError(`${where} is missing from the selected audio manifest`);
      const entry = object(raw, where);
      if (!Object.hasOwn(entry, 'path')) throw new TypeError(`${where} needs its own local audio path`);
      const audioPath = relativePath(own(entry, 'path'), `${where}.path`);
      if (!audioPath.startsWith('audio/') || !audioPath.endsWith('.mp3')) {
        throw new TypeError(`${where}.path must reference local Town audio`);
      }
      const rawMetadata = own(entry, 'metadata');
      const metadata = rawMetadata === undefined ? {} : object(rawMetadata, `${where}.metadata`);
      const recorded = own(metadata, 'recorded');
      const voice = own(entry, 'recordedVoice');
      const hasVoice = typeof voice === 'string' && voice.trim() !== '';
      if (recorded !== true && (Object.hasOwn(metadata, 'recorded') || !hasVoice)) {
        throw new TypeError(`${where} needs positive recording evidence in the selected audio manifest`);
      }
    }
  }
}

/** Loads the selected pack's own Town life files and validates them against its raw audio layer. */
export async function loadTownLifePack(
  read: ReadText,
  packCode: string,
  languageCode: string,
  selectedAudioManifest?: Fields,
): Promise<LoadedTownLifePack | undefined> {
  const code = segment(packCode, 'Town pack code');
  const catalogPath = `content/town/${code}/town_life.json`;
  const dictionaryPath = `content/town/${code}/fact_dictionary.json`;
  const [catalogValue, dictionaryValue] = await Promise.all([
    readOptionalJson(read, catalogPath),
    readOptionalJson(read, dictionaryPath),
  ]);
  if (catalogValue === undefined && dictionaryValue === undefined) return undefined;
  if (catalogValue === undefined) throw new TypeError(`${dictionaryPath} requires missing file ${catalogPath}`);
  if (dictionaryValue === undefined) throw new TypeError(`${catalogPath} requires missing file ${dictionaryPath}`);

  const dictionaryRow = fields(dictionaryValue, ['version', 'locale', 'facts'], dictionaryPath);
  const dictionary: FactDictionary = {
    ...header(dictionaryRow, dictionaryPath, code),
    facts: rows(own(dictionaryRow, 'facts'), `${dictionaryPath}.facts`, parseFact),
  };
  requireValid(validateFactDictionary(dictionary), dictionaryPath);
  const catalogRow = fields(catalogValue, ['version', 'locale', 'storylets'], catalogPath);
  const catalog: TownLifeCatalog = {
    ...header(catalogRow, catalogPath, code),
    storylets: rows(own(catalogRow, 'storylets'), `${catalogPath}.storylets`, parseStorylet),
  };
  requireValid(validateTownLifeCatalog(catalog, dictionary), catalogPath);
  validateAudio(catalog, catalogPath, languageCode, selectedAudioManifest);
  return freezeJson({ catalog, dictionary });
}
