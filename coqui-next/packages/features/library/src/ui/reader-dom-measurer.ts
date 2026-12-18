import {
  courseAttributes,
  type CourseLanguage,
  forScript,
  nocheFont,
  nocheType,
  type NocheTypeStyle,
  typeClass,
} from "@coqui/ui";
import type { MeasureOptions, PageMeasurer } from "../reader-measured-pack.ts";
import type { ReaderFont } from "../reader-model.ts";

export type ReaderFontState = "loading" | "loaded" | "failed";

/**
 * A hidden element inside the reader with the page's own paragraph styles. It is the browser's
 * counterpart of Flutter's `TextPainter`: the pager asks it how tall a run of text is at the page's
 * exact width, font, size, line height and indent.
 *
 * It never decides whether measuring works: a stage that is hidden or collapsed measures as zero. The
 * caller checks `probeMeasurer` whenever the size changes, and lays out only when it passes.
 */
export function createDomMeasurer(
  host: HTMLElement,
  fontClassFor: (font: ReaderFont) => string,
  course: CourseLanguage,
): { readonly measurer: PageMeasurer; readonly dispose: () => void } {
  const doc = host.ownerDocument;
  const attrs = courseAttributes(course);
  const applyCourse = (el: HTMLElement): void => {
    el.setAttribute("lang", attrs.lang);
    el.setAttribute("dir", attrs.dir);
    el.setAttribute("translate", attrs.translate);
    el.setAttribute("data-script", attrs["data-script"]);
  };

  const box = doc.createElement("div");
  box.className = "library-reader-measure";
  box.setAttribute("aria-hidden", "true");
  const paragraph = doc.createElement("p");
  applyCourse(paragraph);
  const cap = doc.createElement("span");
  applyCourse(cap);
  const header = doc.createElement("div");
  header.className = "library-reader-chapter";
  const headerLabel = doc.createElement("span");
  headerLabel.className = `library-reader-chapter-label ${typeClass("label")}`;
  applyCourse(headerLabel);
  const headerTitle = doc.createElement("h2");
  headerTitle.className = `library-reader-chapter-title ${typeClass("bookTitle")}`;
  applyCourse(headerTitle);
  const headerRule = doc.createElement("span");
  headerRule.className = "library-reader-chapter-rule";
  header.append(headerLabel, headerTitle, headerRule);
  box.append(paragraph, cap, header);
  host.append(box);

  const place = (options: MeasureOptions): void => {
    paragraph.className = `library-reader-paragraph ${fontClassFor(options.face)}`;
    paragraph.style.width = `${String(options.width)}px`;
    paragraph.style.setProperty("--library-reader-font-size", `${String(options.textSize)}px`);
    paragraph.style.setProperty("--library-reader-line-height", `${String(options.lineHeight)}px`);
    if (options.indent) paragraph.setAttribute("data-indent", "true");
    else paragraph.removeAttribute("data-indent");
  };

  const measurer: PageMeasurer = {
    textHeight(text, options) {
      place(options);
      paragraph.textContent = text;
      return paragraph.getBoundingClientRect().height;
    },
    dropCapWidth(glyph, options) {
      cap.className = typeClass("dropCap");
      cap.style.setProperty("--library-drop-size", `${String(options.capSize)}px`);
      cap.textContent = glyph;
      return cap.getBoundingClientRect().width;
    },
    chapterHeaderHeight(label, title, width) {
      header.style.width = `${String(width)}px`;
      headerLabel.textContent = label ?? "";
      if (label === null) headerLabel.remove();
      else if (!headerLabel.isConnected) header.prepend(headerLabel);
      headerTitle.textContent = title;
      headerTitle.style.display = title === "" ? "none" : "";
      return header.getBoundingClientRect().height;
    },
  };

  return {
    measurer,
    dispose: () => {
      box.remove();
    },
  };
}

/** Where there is no layout engine at all (jsdom): the estimate is the layout and nothing waits. */
export function domHasNoLayout(): boolean {
  return typeof ResizeObserver === "undefined";
}

function formatFontSpec(style: NocheTypeStyle): string | null {
  if (style.family === nocheFont.system) return null;
  return `${String(style.weight)} ${String(style.size)}px "${style.family}"`;
}

/** The font faces a reader page measures with for a given font setting and script. */
export function readerFontSpecs(font: ReaderFont, script: string): readonly string[] {
  const bodyBase =
    font === "atkinson"
      ? nocheType.bookBodyAtkinson
      : font === "lexend"
        ? nocheType.bookBodyLexend
        : nocheType.bookBody;
  const headingBase = nocheType.bookTitle;
  const specs: string[] = [];
  for (const style of [forScript(bodyBase, script), forScript(headingBase, script)]) {
    const spec = formatFontSpec(style);
    if (spec !== null && !specs.includes(spec)) {
      specs.push(spec);
    }
  }
  return specs;
}

/** Whether the browser has finished loading the font faces needed to measure the reader page. */
export function areReaderFontsReady(font: ReaderFont, script: string): boolean {
  const fonts =
    typeof document !== "undefined" && "fonts" in document
      ? (document as { readonly fonts?: FontFaceSet | null }).fonts
      : null;
  if (fonts == null) {
    return true;
  }
  if (fonts.status === "loading") return false;
  const specs = readerFontSpecs(font, script);
  if (specs.length === 0) return true;
  try {
    return specs.every((spec) => fonts.check(spec));
  } catch {
    return false;
  }
}

/** Waits for the reader's font faces and `document.fonts.ready` to settle, returning `"loaded"` or `"failed"`. */
export async function waitForReaderFonts(
  font: ReaderFont,
  script: string,
): Promise<"loaded" | "failed"> {
  const fonts =
    typeof document !== "undefined" && "fonts" in document
      ? (document as { readonly fonts?: FontFaceSet | null }).fonts
      : null;
  if (fonts == null) {
    return "loaded";
  }
  const specs = readerFontSpecs(font, script);
  if (specs.length === 0) {
    await Promise.allSettled([fonts.ready]);
    return fonts.status === "loading" ? "failed" : "loaded";
  }
  const loads =
    typeof fonts.load === "function"
      ? specs.map((spec) => {
          try {
            return fonts.load(spec);
          } catch (err: unknown) {
            return Promise.reject(err instanceof Error ? err : new Error(String(err)));
          }
        })
      : [];
  const results = await Promise.allSettled([fonts.ready, ...loads]);
  if (results.slice(1).some((result) => result.status === "rejected")) return "failed";
  return areReaderFontsReady(font, script) ? "loaded" : "failed";
}

/** Whether the measurer gives real heights right now. A throw or a zero height means: not valid yet. */
export function probeMeasurer(measurer: PageMeasurer): boolean {
  try {
    const height = measurer.textHeight("mamá mamá mamá", {
      width: 120,
      indent: false,
      textSize: 19,
      lineHeight: 31,
      face: "literata",
    });
    return height > 0 && Number.isFinite(height);
  } catch {
    return false;
  }
}
