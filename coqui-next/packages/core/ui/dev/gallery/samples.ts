import type { CaptionWord, CourseLanguage, NocheIconName, NocheMicState, NocheTabId } from "../../src/index.ts";

export type Direction = "ltr" | "rtl";

export interface Sample {
  readonly course: CourseLanguage;
  readonly dir: Direction;
  readonly place: string;
  readonly other: string;
  readonly caption: readonly CaptionWord[];
  readonly long: readonly CaptionWord[];
  readonly twelve: readonly CaptionWord[];
  readonly mic: Readonly<Record<NocheMicState, string>>;
  readonly pill: string;
  readonly button: string;
  /** The names under the tab bar. */
  readonly tabs: Readonly<Record<NocheTabId, string>>;
  readonly switchLabel: string;
  readonly switchSubtitle: string;
  readonly segments: readonly [string, string, string];
  readonly card: string;
  readonly chip: string;
  readonly section: string;
  readonly count: string;
}

type Glossary = Readonly<Record<string, string>>;

const spanishMeanings: Glossary = {
  La: "the", la: "the", casa: "house", es: "is", muy: "very", azul: "blue", de: "of", mi: "my", abuela: "grandmother", tiene: "has",
  una: "a", puerta: "door", grande: "big", cerca: "near", del: "of the", mar: "sea", donde: "where", siempre: "always",
  desayunamos: "we have breakfast", pan: "bread", con: "with", mantequilla: "butter", antes: "before", caminar: "to walk",
  por: "along", playa: "beach", hasta: "as far as", el: "the", pueblo: "town", vecino: "neighbouring",
};

const arabicMeanings: Glossary = {
  "البيت": "the house", "أزرق": "blue", "وكبير": "and big", "بيت": "house", "جدتي": "my grandmother", "له": "it has", "باب": "door",
  "كبير": "big", "قرب": "near", "البحر": "the sea", "حيث": "where", "نفطر": "we have breakfast", "دائما": "always", "قبل": "before",
  "المشي": "walking", "الخبز": "bread", "مع": "with", "الزبدة": "butter", "أن": "that", "نمشي": "we walk", "على": "on",
  "الشاطئ": "the beach", "حتى": "as far as", "القرية": "the village", "المجاورة": "neighbouring", "ثم": "then", "نعود": "we return",
  "مساء": "in the evening", "إلى": "to", "جدا": "very",
};

function words(texts: readonly string[], glossary: Glossary): CaptionWord[] {
  return texts.map((text) => ({ text, meaning: glossary[text] }));
}

export const spanishSample: Sample = {
  course: { lang: "es" },
  dir: "ltr",
  place: "El patio",
  other: "La cocina",
  caption: words(["La", "casa", "es", "muy", "azul"], spanishMeanings),
  twelve: words(["La", "casa", "de", "mi", "abuela", "tiene", "una", "puerta", "grande", "cerca", "del", "mar"], spanishMeanings),
  long: words(
    "La casa de mi abuela tiene una puerta grande cerca del mar donde siempre desayunamos pan con mantequilla antes de caminar por la playa hasta el pueblo vecino".split(" "),
    spanishMeanings,
  ),
  mic: {
    ready: "Toca y habla",
    listening: "Te escucho",
    thinking: "Un momento",
    theySpeak: "Escucha",
    right: "Muy bien",
    notYet: "Otra vez",
  },
  pill: "Hola",
  button: "Seguir",
  tabs: { library: "Biblioteca", words: "Palabras", map: "Mapa", speak: "Hablar", me: "Yo" },
  switchLabel: "Leer en voz alta",
  switchSubtitle: "La voz sigue el texto",
  segments: ["Lento", "Normal", "Rápido"],
  card: "Hoy repasas diez palabras",
  chip: "la ventana",
  section: "Esta semana",
  count: "3",
};

export const arabicSample: Sample = {
  course: { lang: "ar" },
  dir: "rtl",
  place: "الفناء",
  other: "المطبخ",
  caption: words(["البيت", "أزرق", "جدا", "وكبير"], arabicMeanings),
  twelve: words(["بيت", "جدتي", "له", "باب", "كبير", "قرب", "البحر", "حيث", "نفطر", "دائما", "قبل", "المشي"], arabicMeanings),
  long: words(
    "بيت جدتي له باب كبير قرب البحر حيث نفطر دائما الخبز مع الزبدة قبل أن نمشي على الشاطئ حتى القرية المجاورة ثم نعود مساء إلى البيت".split(" "),
    arabicMeanings,
  ),
  mic: {
    ready: "المس وتكلم",
    listening: "أسمعك",
    thinking: "لحظة",
    theySpeak: "استمع",
    right: "أحسنت",
    notYet: "مرة أخرى",
  },
  pill: "مرحبا",
  button: "التالي",
  tabs: { library: "المكتبة", words: "الكلمات", map: "الخريطة", speak: "تحدث", me: "أنا" },
  switchLabel: "قراءة بصوت عال",
  switchSubtitle: "الصوت يتبع النص",
  segments: ["بطيء", "عادي", "سريع"],
  card: "اليوم تراجع عشر كلمات",
  chip: "النافذة",
  section: "هذا الأسبوع",
  count: "٣",
};

export const galleryIcons: readonly NocheIconName[] = [
  "library", "words", "map", "mic", "me", "close", "back", "chevronDown", "chevronUp", "flame", "play", "videoPlay", "pause", "lock", "check", "plus", "replay",
  "sentenceAgain", "chapters", "lineSpacingTight", "lineSpacingNormal", "lineSpacingLoose", "speaker", "clock", "clipboard", "link", "video", "search", "share",
  "externalLink", "loop", "bookmark", "headphones",
];
