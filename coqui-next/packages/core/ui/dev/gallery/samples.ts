import type { CaptionWord, CourseLanguage, NocheIconName, NocheMicState } from "../../src/index.ts";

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
}

const meanings = ["the", "house", "is", "very", "blue", "and", "has", "a", "big", "door", "near", "sea"];

function words(texts: readonly string[], skip: readonly number[] = []): CaptionWord[] {
  return texts.map((text, index) => (skip.includes(index) ? { text } : { text, meaning: meanings[index % meanings.length] }));
}

export const spanishSample: Sample = {
  course: { lang: "es" },
  dir: "ltr",
  place: "El patio",
  other: "La cocina",
  caption: words(["La", "casa", "es", "muy", "azul"], [2]),
  twelve: words(["La", "casa", "de", "mi", "abuela", "tiene", "una", "puerta", "grande", "cerca", "del", "mar"]),
  long: words(
    "La casa de mi abuela tiene una puerta grande cerca del mar donde siempre desayunamos pan con mantequilla antes de caminar por la playa hasta el pueblo vecino".split(" "),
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
};

export const arabicSample: Sample = {
  course: { lang: "ar" },
  dir: "rtl",
  place: "الفناء",
  other: "المطبخ",
  caption: [{ text: "البيت", meaning: "the house" }, { text: "أزرق", meaning: "blue" }, { text: "جدا" }, { text: "وكبير", meaning: "and big" }],
  twelve: words(["بيت", "جدتي", "له", "باب", "كبير", "قرب", "البحر", "حيث", "نفطر", "دائما", "قبل", "المشي"]),
  long: words(
    "بيت جدتي له باب كبير قرب البحر حيث نفطر دائما الخبز مع الزبدة قبل أن نمشي على الشاطئ حتى القرية المجاورة ثم نعود مساء إلى البيت".split(" "),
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
};

export const galleryIcons: readonly NocheIconName[] = [
  "library", "words", "map", "mic", "me", "close", "back", "chevronDown", "chevronUp", "flame", "play", "videoPlay", "pause", "lock", "check", "plus", "replay",
  "sentenceAgain", "chapters", "lineSpacingTight", "lineSpacingNormal", "lineSpacingLoose", "speaker", "clock", "clipboard", "link", "video", "search", "share",
  "externalLink", "loop", "bookmark", "headphones",
];
