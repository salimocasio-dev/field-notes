export type TextDirection = "ltr" | "rtl";

/**
 * The language of course text. Only `lang` is required: `dir` and `script` are worked out from the
 * BCP 47 tag, and a caller can say them when the tag is not enough.
 */
export interface CourseLanguage {
  readonly lang: string;
  readonly dir?: TextDirection;
  /** ISO 15924 code, for example `Latn` or `Arab`. */
  readonly script?: string;
}

export interface ResolvedCourseLanguage {
  readonly lang: string;
  readonly dir: TextDirection;
  readonly script: string;
}

const rtlScripts = new Set(["Arab", "Hebr", "Thaa", "Syrc", "Nkoo", "Adlm", "Rohg"]);
const rtlLanguages = new Set(["ar", "arc", "ckb", "dv", "fa", "he", "iw", "ks", "nqo", "ps", "sd", "ug", "ur", "yi"]);

// Script of a language written in one script, when the tag does not name one.
const languageScripts: Readonly<Record<string, string>> = {
  ar: "Arab",
  ckb: "Arab",
  fa: "Arab",
  ks: "Arab",
  ps: "Arab",
  sd: "Arab",
  ug: "Arab",
  ur: "Arab",
  arc: "Hebr",
  he: "Hebr",
  iw: "Hebr",
  yi: "Hebr",
  dv: "Thaa",
  nqo: "Nkoo",
  ru: "Cyrl",
  uk: "Cyrl",
  bg: "Cyrl",
  be: "Cyrl",
  el: "Grek",
  hy: "Armn",
  ka: "Geor",
  am: "Ethi",
  hi: "Deva",
  th: "Thai",
  ja: "Jpan",
  ko: "Kore",
  zh: "Hans",
};

const traditionalRegions = new Set(["TW", "HK", "MO"]);

/** Fills `dir` and `script` from the tag. An explicit script subtag wins over the language. */
export function resolveCourseLanguage(course: CourseLanguage): ResolvedCourseLanguage {
  const parts = course.lang.split(/[-_]/);
  const primary = (parts[0] ?? "").toLowerCase();
  const rest = parts.slice(1);
  // A single character starts an extension or private use, whose subtags name no script or region.
  const singleton = rest.findIndex((part) => part.length === 1);
  const subtags = singleton === -1 ? rest : rest.slice(0, singleton);
  const tagScript = subtags.find((part) => /^[A-Za-z]{4}$/.test(part));
  const region = subtags.find((part) => /^(?:[A-Za-z]{2}|\d{3})$/.test(part))?.toUpperCase();
  const named = tagScript ? tagScript.charAt(0).toUpperCase() + tagScript.slice(1).toLowerCase() : undefined;
  const fromLanguage = primary === "zh" && region !== undefined && traditionalRegions.has(region) ? "Hant" : languageScripts[primary];
  const script = course.script ?? named ?? fromLanguage ?? "Latn";
  // The script decides the direction when one is given, by prop or by tag; else the language does.
  const given = course.script ?? named;
  const givenName = given === undefined ? undefined : given.charAt(0).toUpperCase() + given.slice(1).toLowerCase();
  const rtl = givenName !== undefined ? rtlScripts.has(givenName) : rtlLanguages.has(primary);
  return { lang: course.lang, dir: course.dir ?? (rtl ? "rtl" : "ltr"), script };
}

export interface CourseAttributes {
  readonly lang: string;
  readonly dir: TextDirection;
  readonly translate: "no";
  readonly "data-script": string;
}

/** The attributes every container of course-language text carries. */
export function courseAttributes(course: CourseLanguage): CourseAttributes {
  const { lang, dir, script } = resolveCourseLanguage(course);
  return { lang, dir, translate: "no", "data-script": script };
}
