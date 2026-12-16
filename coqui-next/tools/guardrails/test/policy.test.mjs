import assert from "node:assert/strict";
import { test } from "node:test";
import { runCheck } from "../checks.mjs";
import { fails, inputs, lanes, passes, root } from "./fixtures.mjs";

const screen = root.words + "/src/screen.tsx";
const css = root.words + "/src/screen.css";
const ui = root.ui + "/src/theme.css";
const index = root.app + "/index.html";
const releaseFile = root.app + "/dist/assets/chunk.js";
const html = '<!doctype html><HTML lang=en TRANSLATE=no><head><META content=notranslate name=google></head><body></body></HTML>';

test("strict permits unknown and explained expected type errors", () => {
  passes("strict", inputs([screen, 'const s = "any";\n// @ts-expect-error: exercising wrong input type\nconst x: unknown = s;']));
});
test("strict checks any, assertions and unsafe comment suppressions in tests and source", () => {
  const testFile = root.service + "/test/fixture.ts";
  fails("strict", inputs([testFile, "\nlet x: any;"]), testFile, "any", 2);
  fails("strict", inputs([screen, "type T = Array<any>;"]), screen, "any");
  fails("strict", inputs([screen, "const x = value!;"]), screen, "assertion");
  fails("strict", inputs([screen, "// @ts-ignore\nconst x = v;"]), screen, "ts-comment");
  fails("strict", inputs([screen, "/* @ts-nocheck */\nconst x = v;"]), screen, "ts-comment");
  fails("strict", inputs([screen, "// @ts-expect-error: short\nconst x = v;"]), screen, "ts-comment");
  fails("strict", inputs([screen, "const x = v; // eslint-disable-line no-unsafe"]), screen, "lint-comment");
});
test("strict detects inherited and local config opt-outs", () => {
  const config = root.words + "/tsconfig.json";
  passes("strict", inputs([config, '{"extends":"./base.json"}'],
    [root.words + "/base.json", '{"compilerOptions":{"strict":true}}']));
  fails("strict", inputs([config, '{"compilerOptions":{"strict":true,"noImplicitAny":false}}']), config, "config");
  fails("strict", inputs([config, '{"compilerOptions":{"strict":false}}']), config, "config");
  fails("strict", inputs([config, '{"extends":"./base.json"}'],
    [root.words + "/base.json", '{"compilerOptions":{"strict":true,"noCheck":true}}']),
    root.words + "/base.json", "config");
});

test("size counts exactly 1500 and 1501 physical lines with any final newline", () => {
  for (const separator of ["\n", "\r\n", "\r"]) {
    for (const ending of ["", separator]) {
      passes("size", inputs([screen, Array(1500).fill("// line").join(separator) + ending]));
      fails("size", inputs([screen, Array(1501).fill("// line").join(separator) + ending]),
        screen, "limit", 1501);
    }
  }
});
test("size scans service production and production folders that look like tests or output", () => {
  const text = "x\n".repeat(1501);
  for (const file of [root.service + "/src/process.ts", root.words + "/src/test/long.test.tsx",
    root.words + "/src/build/long.ts"]) fails("size", inputs([file, text]), file, "limit", 1501);
  passes("size", inputs([root.words + "/build/bundle.ts", text], [root.words + "/test/fixture.ts", text]));
});

test("Noche allows UI token declarations and token usage", () => {
  passes("noche", inputs(
    [ui, ":root { --noche-next: #e69f00; --noche-body-family: Atkinson; --noche-body-size: 16px; }"],
    [css, ".primary { color: var(--noche-next); font-family: var(--noche-body-family); font-size: var(--noche-body-size); }"],
    [screen, '<><MapDisc tone="next"/><button style={{ color: NocheColors.next, fontSize: NocheType.bodySize }}>Next</button></>;'],
  ));
});
test("Noche rejects inline and CSS raw colors, red even in UI, and raw fonts", () => {
  fails("noche", inputs([css, ".sample { color: #123456; }"]), css, "color");
  fails("noche", inputs([css, ".sample { color: rgba(20 30 40 / 90%); }"]), css, "color");
  fails("noche", inputs([css, ".sample{color: hsla(195, 70%, 55%, .5);}"]), css, "color");
  fails("noche", inputs([screen, '<div style={{ color: "#" + "24009f" }} />;']), screen, "color");
  fails("noche", inputs([ui, ":root { --warning: #ff0000; }"]), ui, "red");
  fails("noche", inputs([ui, ".miss { color: hsl(.99turn 70% 50%); }"]), ui, "red");
  fails("noche", inputs([screen, '<div className="bg-red-600" />;']), screen, "red");
  fails("noche", inputs([screen, '<div style={{ fontFamily: "Arial", fontSize: 18 }} />;']), screen, "font");
  fails("noche", inputs([css, ".label { font: bold 22px Arial; }"]), css, "font");
});
test("Noche counts one orange next action and permits the Map disc", () => {
  fails("noche", inputs([screen, '<main><button style={{color: NocheColors.next}}/><button variant="next"/></main>;']),
    screen, "orange");
  fails("noche", inputs([screen, '<main><NextAction/><button className="bg-noche-next"/></main>;']),
    screen, "orange");
  fails("noche", inputs([css, ".screen .a {color:var(--noche-next)} .screen .b{background:var(--noche-next)}"]),
    css, "orange");
  passes("noche", inputs([css, ".map-disc {color:var(--noche-next)} .next-action {background:var(--noche-next)}"]));
  passes("noche", inputs([screen, '<main><NocheMapDisc variant="next" /><button variant="next" /></main>;']));
  fails("noche", inputs([screen, '<p style={{ color: NocheColors.next }}>Decorative</p>;']), screen, "orange");
  fails("noche", inputs([screen, 'node.style.fontSize = "16px";']), screen, "font");
});

test("motion requires an effective CSS override on the same selectors", () => {
  passes("motion", inputs([css, ".tile { transition: opacity .2s } @media (prefers-reduced-motion: reduce) { .tile { transition: none } }"]));
  passes("motion", inputs([css, "@media (prefers-reduced-motion: no-preference) { .tile { animation: fade 1s } }"]));
  passes("motion", inputs([css, ".tile { animation: fade 1s } @media (prefers-reduced-motion:reduce) { *, *::before { animation-duration: 0s !important } }"]));
  fails("motion", inputs([css, "/* prefers-reduced-motion */\n.tile { animation: fade 1s }"]), css, "reduced", 2);
  fails("motion", inputs([css, ".tile{transition:opacity .2s} @media (prefers-reduced-motion:reduce){.other{transition:none}}"]),
    css, "reduced");
  fails("motion", inputs([css, ".tile{transition:opacity .2s} @media (prefers-reduced-motion:reduce){.tile{transition:opacity .5s}}"]),
    css, "reduced");
  fails("motion", inputs([css, ".tile{animation:fade .2s} @media (prefers-reduced-motion:reduce) and (min-width: 1000px) {.tile{animation:none}}"]),
    css, "reduced");
});
test("motion requires scripted motion to be guarded by a real preference", () => {
  const setup = 'const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;';
  passes("motion", inputs([screen, setup + 'if (!reduced) node.animate(frames);']));
  passes("motion", inputs([screen, setup + 'function draw() { if (reduced) return; requestAnimationFrame(draw); }']));
  passes("motion", inputs([screen, setup + 'const style = { transition: reduced ? "none" : "opacity .2s" };']));
  fails("motion", inputs([screen, setup + 'node.animate(frames);']), screen, "reduced");
  fails("motion", inputs([screen, "const reducedMotion = true; if (!reducedMotion) node.animate(frames);"]), screen, "reduced");
  fails("motion", inputs([screen, 'node.scrollIntoView({ behavior: "smooth" });']), screen, "reduced");
  fails("motion", inputs([screen, '<div style={{animation: "pulse 1s"}}/>;']), screen, "reduced");
});

test("pedagogy requires the actual root and Google meta for an existing app", () => {
  passes("pedagogy", inputs([index, html]));
  passes("pedagogy", inputs([root.words + "/src/book.ts", "export {};"]));
  fails("pedagogy", inputs([root.app + "/package.json", '{"name":"coqui"}']), index, "translate");
  fails("pedagogy", inputs([index, '<html translate=yes translate=no><head><meta name=google content=notranslate></head>']),
    index, "translate");
  fails("pedagogy", inputs([index, '<html><head><!-- <html translate=no> --><script>const demo = "<meta name=google content=notranslate>";</script></head>']),
    index, "notranslate");
  fails("pedagogy", inputs([index, '<html translate=no><head><template><meta name=google content=notranslate></template></head>']),
    index, "notranslate");
  assert.equal(runCheck("pedagogy", inputs(), lanes, ["apps/coqui"])[0].rule, "pedagogy.translate");
});
test("pedagogy allows family words, word-tap meanings and hosted YouTube captions", () => {
  passes("pedagogy", inputs([index, html.replace("</body>", '<iframe title="YouTube" src="https://www.youtube-nocookie.com/embed/id?cc_load_policy=1"></iframe></body>')],
    [screen, '<p>Mami, Papi, papá y mamá. Nenene, Nenal y encariñado.</p>; const wordTap = { word: "mesa", meaning: "table" };']));
});
test("pedagogy catches exact Unicode pet names and self-report controls across source and data", () => {
  fails("pedagogy", inputs([screen, '<button>I <b>said</b> it</button>;']), screen, "honor");
  fails("pedagogy", inputs([screen, 'const instruction = "swipe-to-rate";']), screen, "honor");
  fails("pedagogy", inputs([screen, '<p>Hola, mi <em>amor</em>.</p>;']), screen, "pet-name");
  fails("pedagogy", inputs([screen, '<p>Hola, nene.</p>;']), screen, "pet-name");
  fails("pedagogy", inputs([screen, 'const line = "¡NENA!";']), screen, "pet-name");
  const json = root.app + "/src/lines.json";
  fails("pedagogy", inputs([json, '{"voice":"Hola, carin\\u0303o."}',], [index, html]), json, "pet-name");
  fails("pedagogy", inputs([index, html.replace("</body>", '<p>¡Cari&#241;o!</p></body>')]), index, "pet-name");
});

test("release permits public config and dev-only QA, including early returns", () => {
  passes("release", inputs(
    [root.app + "/.env", "VITE_PUBLIC_API_BASE_URL=https://example.org\nVITE_SUPABASE_ANON_KEY=public"],
    [screen, 'if (import.meta.env.DEV) { window.__COQUI_QA = buildHarness(); }'],
    [root.app + "/src/dev.tsx", 'function dev() { if (!import.meta.env.DEV) return; window.__COQUI_QA = true; }'],
    [root.app + "/test/fixture.ts", 'window.__COQUI_QA = true;'],
    [releaseFile, 'console.log("release");'],
  ));
});
test("release blocks exposed VITE secrets and QA hooks in source and release output", () => {
  const env = root.app + "/.env.production";
  const output = runCheck("release", inputs([env, "# comment\nVITE_OPENAI_API_KEY=must-never-print"]), lanes);
  assert.equal(output[0].rule, "release.secret");
  assert.ok(!JSON.stringify(output).includes("must-never-print"));
  fails("release", inputs([screen, 'use(import.meta.env["VITE_" + "AUTH_TOKEN"]);']), screen, "secret");
  fails("release", inputs([screen, '// import.meta.env.DEV\nwindow.__COQUI_QA = true;']), screen, "qa-hook", 2);
  fails("release", inputs([screen, 'if (import.meta.env.DEV || ready) window.__COQUI_QA = true;']), screen, "qa-hook");
  fails("release", inputs([releaseFile, 'if(import.meta.env.DEV)window["__COQUI_QA"]=1;']), releaseFile, "qa-hook");
});
