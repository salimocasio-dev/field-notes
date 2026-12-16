import { hasMembers, hasMethods } from './capability';
import {
  jsonInt,
  jsonIntOrNull,
  jsonMap,
  jsonStrings,
  optionalString,
  own,
  requireArray,
  requireNumber,
  requireRecord,
  requireString,
} from './json';
import { type Language, SPANISH, SPANISH_CALL_AGENT_ID } from './language';

// course.dart: Place (curso.js, CURSO.lugares)
export interface Place {
  readonly id: string;
  readonly n: number;
  readonly name: string;
  readonly en: string;
  readonly fork: string | null;
  readonly stories: readonly string[];
  readonly pictureStories: readonly string[];
  readonly routines: readonly string[];
  readonly scenes: readonly string[];
}

// course.dart: Place.fromJson
export function parsePlace(json: unknown): Place {
  const record = requireRecord(json, 'Place');
  return {
    id: requireString(record['id'], 'Place.id'),
    n: jsonInt(record['n']),
    name: requireString(record['nombre'], 'Place.nombre'),
    en: requireString(record['en'], 'Place.en'),
    fork: optionalString(record['fork'], 'Place.fork'),
    stories: jsonStrings(record['cuentos']),
    pictureStories: jsonStrings(record['dibujos']),
    routines: jsonStrings(record['haz']),
    scenes: jsonStrings(record['escenas']),
  };
}

// course.dart: Place.toJson
export function placeToJson(place: Place): Record<string, unknown> {
  return {
    id: place.id,
    n: place.n,
    nombre: place.name,
    en: place.en,
    ...(place.fork === null ? {} : { fork: place.fork }),
    ...(place.stories.length === 0 ? {} : { cuentos: [...place.stories] }),
    ...(place.pictureStories.length === 0 ? {} : { dibujos: [...place.pictureStories] }),
    ...(place.routines.length === 0 ? {} : { haz: [...place.routines] }),
    ...(place.scenes.length === 0 ? {} : { escenas: [...place.scenes] }),
  };
}

// course.dart: StoryMeta (curso.js, CURSO.cuentos)
export interface StoryMeta {
  readonly id: string;
  readonly title: string;
  readonly minutes: number;
  /** Lowest app number that can play this story; null means any app. */
  readonly minApp: number | null;
}

// course.dart: StoryMeta.fromJson
export function parseStoryMeta(id: string, json: unknown): StoryMeta {
  const record = requireRecord(json, 'StoryMeta');
  return {
    id,
    title: requireString(record['t'], 'StoryMeta.t'),
    minutes: jsonInt(record['min']),
    minApp: jsonIntOrNull(record['minApp']),
  };
}

// course.dart: StoryMeta.toJson (the id is the map key, not a field)
export function storyMetaToJson(meta: StoryMeta): Record<string, unknown> {
  return {
    t: meta.title,
    min: meta.minutes,
    ...(meta.minApp === null ? {} : { minApp: meta.minApp }),
  };
}

// course.dart: ClipInfo
/** One recorded line. */
export interface ClipInfo {
  readonly id: string;
  readonly who: string;
  readonly text: string;
  readonly habla: string | null;
  readonly startMs: number;
  readonly endMs: number;
  readonly url: string;
}

// course.dart: PictureSpec
export interface PictureSpec {
  /** `esc`: a picture drawn by another scene than its file's; null is the file's scene. */
  readonly scene: string | null;
  readonly set: Readonly<Record<string, unknown>>;
  readonly cam: readonly number[];
}

// course.dart: PictureSpec.fromJson
export function parsePictureSpec(json: unknown): PictureSpec {
  const record = requireRecord(json, 'PictureSpec');
  return {
    scene: optionalString(record['esc'], 'PictureSpec.esc'),
    set: jsonMap(record['set']),
    cam: requireArray(record['cam'], 'PictureSpec.cam').map((value) =>
      requireNumber(value, 'PictureSpec.cam'),
    ),
  };
}

// course.dart: PictureSpec.toJson
export function pictureSpecToJson(picture: PictureSpec): Record<string, unknown> {
  return {
    ...(picture.scene === null ? {} : { esc: picture.scene }),
    ...(Object.keys(picture.set).length === 0 ? {} : { set: picture.set }),
    cam: [...picture.cam],
  };
}

// course.dart: ReviewPair (cual-*.json)
export interface ReviewPair {
  readonly word: string;
  readonly say: string;
  readonly scene: string;
  readonly yes: PictureSpec;
  readonly no: PictureSpec;
}

// course.dart: ReviewPair.fromJson
export function parseReviewPair(json: unknown, scene: string): ReviewPair {
  const record = requireRecord(json, 'ReviewPair');
  return {
    word: requireString(record['w'], 'ReviewPair.w'),
    say: requireString(record['say'], 'ReviewPair.say'),
    scene,
    yes: parsePictureSpec(jsonMap(record['si'])),
    no: parsePictureSpec(jsonMap(record['no'])),
  };
}

// course.dart: ReviewPair.toJson (the scene is the file's, not the item's)
export function reviewPairToJson(pair: ReviewPair): Record<string, unknown> {
  return {
    w: pair.word,
    say: pair.say,
    si: pictureSpecToJson(pair.yes),
    no: pictureSpecToJson(pair.no),
  };
}

// course.dart: LevelItem (nivel.js, NV)
export interface LevelItem {
  readonly word: string;
  readonly step: number;
  /** Four pictures, the first is the one that fits. */
  readonly pictures: readonly (readonly unknown[])[];
}

// course.dart: LevelItem.fromJson
export function parseLevelItem(json: unknown): LevelItem {
  const record = requireRecord(json, 'LevelItem');
  return {
    word: requireString(record['w'], 'LevelItem.w'),
    step: jsonInt(record['s']),
    pictures: requireArray(record['p'], 'LevelItem.p').map((picture) => [
      ...requireArray(picture, 'LevelItem.p'),
    ]),
  };
}

// course.dart: LevelItem.toJson
export function levelItemToJson(item: LevelItem): Record<string, unknown> {
  return { w: item.word, s: item.step, p: item.pictures.map((picture) => [...picture]) };
}

// course.dart: CallBrief (llamada.js, LLAMADAS)
/** What the call partner is told for one call of a place. */
export interface CallBrief {
  readonly id: string;
  readonly placeId: string;
  readonly title: string;
  readonly jobEn: string;
  readonly minutes: number;
  readonly job: string;
  readonly opening: string;
  readonly photo: string | null;
  readonly isMain: boolean;
  readonly agentId: string;
}

export interface CallBriefInput {
  readonly placeId: string;
  readonly minutes: number;
  readonly job: string;
  readonly opening: string;
  readonly id?: string | null;
  readonly title?: string;
  readonly jobEn?: string;
  readonly photo?: string | null;
  readonly isMain?: boolean;
  readonly agentId?: string;
}

// course.dart: CallBrief constructor
export function makeCallBrief(input: CallBriefInput): CallBrief {
  return {
    id: input.id ?? input.placeId,
    placeId: input.placeId,
    title: input.title ?? '',
    jobEn: input.jobEn ?? '',
    minutes: input.minutes,
    job: input.job,
    opening: input.opening,
    photo: input.photo ?? null,
    isMain: input.isMain ?? true,
    agentId: input.agentId ?? SPANISH_CALL_AGENT_ID,
  };
}

// course.dart: CallBrief.fromJson
export function parseCallBrief(
  placeId: string,
  json: unknown,
  agentId: string | null = null,
): CallBrief {
  const record = requireRecord(json, 'CallBrief');
  const isMain = record['isMain'] ?? true;
  if (typeof isMain !== 'boolean') throw new TypeError('CallBrief.isMain must be a bool.');
  return makeCallBrief({
    id: optionalString(record['id'], 'CallBrief.id'),
    placeId,
    title: optionalString(record['title'], 'CallBrief.title') ?? '',
    jobEn: optionalString(record['jobEn'], 'CallBrief.jobEn') ?? '',
    minutes: jsonInt(record['minutos']),
    job: requireString(record['job'], 'CallBrief.job'),
    opening: requireString(record['opening'], 'CallBrief.opening'),
    photo: optionalString(record['foto'], 'CallBrief.foto'),
    isMain,
    agentId:
      agentId ??
      optionalString(record['agentId'], 'CallBrief.agentId') ??
      optionalString(record['agentid'], 'CallBrief.agentid') ??
      SPANISH_CALL_AGENT_ID,
  });
}

// course.dart: CallBrief.toJson
export function callBriefToJson(brief: CallBrief): Record<string, unknown> {
  return {
    ...(brief.id === brief.placeId ? {} : { id: brief.id }),
    ...(brief.title === '' ? {} : { title: brief.title }),
    ...(brief.jobEn === '' ? {} : { jobEn: brief.jobEn }),
    minutos: brief.minutes,
    job: brief.job,
    opening: brief.opening,
    ...(brief.photo === null ? {} : { foto: brief.photo }),
    ...(brief.isMain ? {} : { isMain: brief.isMain }),
    ...(brief.agentId === SPANISH_CALL_AGENT_ID ? {} : { agentId: brief.agentId }),
  };
}

// course.dart: BookPage (libros/*.json)
export interface BookPage {
  readonly image: string;
  readonly clips: readonly string[];
}

// course.dart: BookPage.fromJson
export function parseBookPage(json: unknown): BookPage {
  const record = requireRecord(json, 'BookPage');
  return { image: requireString(record['img'], 'BookPage.img'), clips: jsonStrings(record['clips']) };
}

// course.dart: BookPage.toJson
export function bookPageToJson(page: BookPage): Record<string, unknown> {
  return { img: page.image, clips: [...page.clips] };
}

// course.dart: Book (libros/*.json)
export interface Book {
  readonly id: string;
  readonly title: string;
  /** `lee`. */
  readonly readable: boolean;
  readonly pages: readonly BookPage[];
}

// course.dart: Book.fromJson
export function parseBook(json: unknown): Book {
  const record = requireRecord(json, 'Book');
  return {
    id: requireString(record['id'], 'Book.id'),
    title: requireString(record['title'], 'Book.title'),
    readable: record['lee'] === true,
    pages: requireArray(record['pages'], 'Book.pages').map((page) => parseBookPage(jsonMap(page))),
  };
}

// course.dart: Book.toJson
export function bookToJson(book: Book): Record<string, unknown> {
  return {
    id: book.id,
    title: book.title,
    lee: book.readable,
    pages: book.pages.map(bookPageToJson),
  };
}

// course.dart: HeardLine (app.html, oidoEn)
export interface HeardLine {
  readonly storyId: string;
  readonly storyTitle: string;
  readonly clipId: string;
  readonly text: string;
}

// course.dart: CourseCatalog
/** The course: places, stories, review pairs, level check, calls, clips, books. */
export interface CourseCatalog {
  load(): Promise<void>;
  readonly places: readonly Place[];
  meta(id: string): StoryMeta | null;
  /** The raw story file. */
  story(id: string): Promise<Readonly<Record<string, unknown>>>;
  book(id: string): Promise<Book | null>;
  readonly pairs: readonly ReviewPair[];
  /** Matched on `normalize`. */
  pairFor(word: string): ReviewPair | null;
  readonly levelItems: readonly LevelItem[];
  callFor(placeId: string): CallBrief | null;
  clip(id: string): ClipInfo | null;
  fixedClip(role: string): string;
  readonly goodbyeWords: readonly string[];
  /** `max` defaults to 5. */
  linesWith(word: string, storyIds: Iterable<string>, max?: number): Promise<readonly HeardLine[]>;
}

// language.dart: LanguageCatalog
export interface LanguageCatalog {
  readonly language: Language;
}

export function supportsLanguageCatalog(
  course: CourseCatalog,
): course is CourseCatalog & LanguageCatalog {
  return hasMembers(course, 'language');
}

// language.dart: CourseLanguage.language
export function courseLanguage(course: CourseCatalog): Language {
  return supportsLanguageCatalog(course) ? course.language : SPANISH;
}

// course.dart: CallsCatalog
export interface CallsCatalog {
  callsFor(placeId: string): readonly CallBrief[];
}

export function supportsCalls(course: CourseCatalog): course is CourseCatalog & CallsCatalog {
  return hasMethods(course, 'callsFor');
}

// course.dart: CourseCalls.callsFor
export function callsFor(course: CourseCatalog, placeId: string): readonly CallBrief[] {
  if (supportsCalls(course)) return course.callsFor(placeId);
  const only = course.callFor(placeId);
  return only === null ? [] : [only];
}

// course.dart: MinAppCatalog
export interface MinAppCatalog {
  /** Lowest app number that can play this course; null means any app. */
  readonly minApp: number | null;
}

export function supportsMinAppCatalog(
  course: CourseCatalog,
): course is CourseCatalog & MinAppCatalog {
  return hasMembers(course, 'minApp');
}

// course.dart: CourseMinApp.minApp
export function courseMinApp(course: CourseCatalog): number | null {
  return supportsMinAppCatalog(course) ? course.minApp : null;
}

// course.dart: CourseMinApp.minAppFor
export function minAppFor(course: CourseCatalog, storyId: string): number | null {
  const courseMin = courseMinApp(course);
  const storyMin = course.meta(storyId)?.minApp ?? null;
  if (courseMin === null) return storyMin;
  if (storyMin === null) return courseMin;
  return Math.max(courseMin, storyMin);
}

// course.dart: WordTableCatalog
export interface WordTableCatalog {
  /** Game ID to target-language word. */
  readonly wordTable: Readonly<Record<string, string>>;
  resolveWord(testedId: string, storyPalabras?: Readonly<Record<string, unknown>> | null): string;
}

export function supportsWordTable(
  course: CourseCatalog,
): course is CourseCatalog & WordTableCatalog {
  return hasMethods(course, 'resolveWord') && hasMembers(course, 'wordTable');
}

// course.dart: CourseWordTable.wordTable
export function wordTableOf(course: CourseCatalog): Readonly<Record<string, string>> {
  return supportsWordTable(course) ? course.wordTable : {};
}

// course.dart: CourseWordTable.resolveWord
export function resolveWord(
  course: CourseCatalog,
  testedId: string,
  storyPalabras: Readonly<Record<string, unknown>> | null = null,
): string {
  if (supportsWordTable(course)) return course.resolveWord(testedId, storyPalabras);
  const value = storyPalabras === null ? undefined : own(storyPalabras, testedId);
  return typeof value === 'string' && value !== '' ? value : testedId;
}
