import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { courseAttributes, resolveCourseLanguage } from "../src/language/course.ts";
import { CourseText } from "../src/language/CourseText.tsx";

describe("resolveCourseLanguage", () => {
  it.each([
    ["es", "ltr", "Latn"],
    ["es-MX", "ltr", "Latn"],
    ["en", "ltr", "Latn"],
    ["ar", "rtl", "Arab"],
    ["ar-EG", "rtl", "Arab"],
    ["fa", "rtl", "Arab"],
    ["ur", "rtl", "Arab"],
    ["he", "rtl", "Hebr"],
    ["iw", "rtl", "Hebr"],
    ["yi", "rtl", "Hebr"],
    ["dv", "rtl", "Thaa"],
    ["nqo", "rtl", "Nkoo"],
    ["ckb", "rtl", "Arab"],
    ["ps", "rtl", "Arab"],
    ["sd", "rtl", "Arab"],
    ["ug", "rtl", "Arab"],
    ["ks", "rtl", "Arab"],
    ["arc", "rtl", "Hebr"],
  ])("%s is %s in %s", (lang, dir, script) => {
    expect(resolveCourseLanguage({ lang })).toEqual({ lang, dir, script });
  });

  it("direction follows an explicit script, by prop or by tag, else the language", () => {
    expect(resolveCourseLanguage({ lang: "az", script: "Arab" }).dir).toBe("rtl");
    expect(resolveCourseLanguage({ lang: "ar", script: "Latn" }).dir).toBe("ltr");
    expect(resolveCourseLanguage({ lang: "ar-Latn" }).dir).toBe("ltr");
    expect(resolveCourseLanguage({ lang: "az-Arab" }).dir).toBe("rtl");
    expect(resolveCourseLanguage({ lang: "ar" }).dir).toBe("rtl");
    expect(resolveCourseLanguage({ lang: "ar", script: "Latn", dir: "rtl" }).dir).toBe("rtl");
  });

  it("the made-up language tag rtl is not a right-to-left language", () => {
    expect(resolveCourseLanguage({ lang: "rtl" }).dir).toBe("ltr");
  });

  it("an explicit script subtag wins over the language", () => {
    expect(resolveCourseLanguage({ lang: "az-Arab" })).toEqual({ lang: "az-Arab", dir: "rtl", script: "Arab" });
    expect(resolveCourseLanguage({ lang: "pa-Arab" })).toMatchObject({ dir: "rtl", script: "Arab" });
    expect(resolveCourseLanguage({ lang: "ar-Latn" })).toEqual({ lang: "ar-Latn", dir: "ltr", script: "Latn" });
    expect(resolveCourseLanguage({ lang: "ur-Latn" })).toMatchObject({ dir: "ltr", script: "Latn" });
    expect(resolveCourseLanguage({ lang: "uz-Cyrl" })).toMatchObject({ dir: "ltr", script: "Cyrl" });
  });

  it.each([
    ["x-Hebr", "Hebr"],
    ["x-Thaa", "Thaa"],
    ["x-Syrc", "Syrc"],
    ["x-Nkoo", "Nkoo"],
    ["x-Adlm", "Adlm"],
    ["x-Rohg", "Rohg"],
  ])("script subtag %s is right to left", (lang, script) => {
    expect(resolveCourseLanguage({ lang })).toMatchObject({ dir: "rtl", script });
  });

  it.each([
    ["ar-u-nu-latn", "rtl", "Arab"],
    ["ar-EG-u-nu-latn", "rtl", "Arab"],
    ["ar-Latn-u-nu-arab", "ltr", "Latn"],
    ["es-x-arab", "ltr", "Latn"],
    ["zh-u-rg-twzzzz", "ltr", "Hans"],
    ["zh-TW-u-nu-hant", "ltr", "Hant"],
    ["zh-x-tw", "ltr", "Hans"],
  ])("%s takes nothing from an extension or private use: %s in %s", (lang, dir, script) => {
    expect(resolveCourseLanguage({ lang })).toEqual({ lang, dir, script });
  });

  it("reads the subtag in any case and with an underscore", () => {
    expect(resolveCourseLanguage({ lang: "AR" })).toMatchObject({ dir: "rtl" });
    expect(resolveCourseLanguage({ lang: "sr_cyrl" })).toMatchObject({ script: "Cyrl", dir: "ltr" });
  });

  it("knows a few scripts of languages with one script, and Hant by region", () => {
    expect(resolveCourseLanguage({ lang: "ru" }).script).toBe("Cyrl");
    expect(resolveCourseLanguage({ lang: "zh" }).script).toBe("Hans");
    expect(resolveCourseLanguage({ lang: "zh-TW" }).script).toBe("Hant");
    expect(resolveCourseLanguage({ lang: "ja" }).script).toBe("Jpan");
  });

  it("explicit dir and script win", () => {
    expect(resolveCourseLanguage({ lang: "es", dir: "rtl", script: "Arab" })).toEqual({ lang: "es", dir: "rtl", script: "Arab" });
    expect(resolveCourseLanguage({ lang: "ar", dir: "ltr" })).toMatchObject({ dir: "ltr", script: "Arab" });
  });
});

describe("courseAttributes and CourseText", () => {
  it("gives lang, dir, translate=no and the script", () => {
    expect(courseAttributes({ lang: "ar" })).toEqual({ lang: "ar", dir: "rtl", translate: "no", "data-script": "Arab" });
  });

  it("renders every tag with them", () => {
    for (const tag of ["span", "p", "div", "h1", "h2", "h3"] as const) {
      const { unmount } = render(
        <CourseText course={{ lang: "ar" }} as={tag} type="lessonLine">
          {tag}
        </CourseText>,
      );
      const element = screen.getByText(tag);
      expect(element.tagName.toLowerCase()).toBe(tag);
      expect(element).toHaveAttribute("lang", "ar");
      expect(element).toHaveAttribute("dir", "rtl");
      expect(element).toHaveAttribute("translate", "no");
      expect(element).toHaveAttribute("data-script", "Arab");
      expect(element).toHaveClass("noche-type-lesson-line");
      unmount();
    }
  });

  it("is a span by default", () => {
    render(<CourseText course={{ lang: "es" }}>hola</CourseText>);
    expect(screen.getByText("hola").tagName).toBe("SPAN");
    expect(screen.getByText("hola")).toHaveAttribute("dir", "ltr");
  });
});
