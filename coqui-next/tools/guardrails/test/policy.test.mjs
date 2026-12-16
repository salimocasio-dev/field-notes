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
test("strict treats triple-slash TypeScript suppressions as directives", () => {
  passes("strict", inputs([screen, "/// @ts-expect-error: intentional invalid assignment\nconst n: number = 'bad';"]));
  fails("strict", inputs([screen, "\n/// @ts-ignore\nconst n: number = 'bad';"]),
    screen, "ts-comment", 2);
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
test("size caps both module and CommonJS TypeScript source files", () => {
  for (const extension of [".mts", ".cts"]) {
    const file = root.service + "/src/worker" + extension;
    const atLimit = "x\r\n".repeat(1500);
    passes("size", inputs([file, atLimit]));
    fails("size", inputs([file, atLimit + "x"]), file, "limit", 1501);
  }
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
test("Noche checks color and typography on JSX attributes", () => {
  passes("noche", inputs([screen,
    '<svg><stop stopColor={NocheColors.text}/><text fill="var(--noche-text)" stroke={NocheColors.text} fontFamily="var(--noche-body-family)" fontSize={NocheType.bodySize}/></svg>;']));
  for (const code of ['<path fill="#f00"/>;', '<stop stopColor="#123456"/>;', '<path stroke="rgb(18 52 86)"/>;'])
    fails("noche", inputs([screen, code]), screen, "color");
  fails("noche", inputs([screen, '<path fill="#f00"/>;']), screen, "red");
  for (const code of ['<text fontSize={18}/>;', '<text fontFamily="Arial"/>;'])
    fails("noche", inputs([screen, code]), screen, "font");
});
test("Noche checks packed Three.js colors without checking unrelated bitmasks", () => {
  const stage = root.stage + "/src/scene.ts";
  const theme = root.ui + "/src/theme.ts";
  passes("noche", inputs([stage, "const activeMask = 0xff0000;\nconst material = { color: NocheColors.text };"],
    [theme, "const cool = new Color(0x123456);"]));
  for (const code of ["new Color(0xff0000);", "mesh.material.color.setHex(0x123456);",
    "const material = { color: 0x123456 };"])
    fails("noche", inputs([stage, code]), stage, "color");
  fails("noche", inputs([theme, "new Color(0xff0000);"]), theme, "red");
});
test("Three.js color setters and constructors cannot opt into red", () => {
  const stage = root.stage + "/src/scene.ts";
  for (const code of [
    'new Color("red")', 'new THREE.Color("crimson")', 'mat.color.set("red")',
    'mat.emissive.set(0xff0000)', 'mat.specular.set("dark" + "red")',
    'new Color(1, 0, 0)', 'mat.color.setRGB(1, 0, 0)', 'light.color.setStyle("RED")',
  ]) fails("noche", inputs([stage, code]), stage, "red");
  passes("noche", inputs([stage, 'const label = "red"; map.set("red", 1); mat.color.set(NocheColors.text);'],
    [screen, '<path strokeWidth={2} fillOpacity={1} style={{ borderWidth: 1 }} />;']));
});
test("Noche checks HTML style blocks and attributes and ignores comments", () => {
  passes("noche", inputs([index, [
    '<!-- <div style="color:#f00; font-size:21px"></div> -->',
    '<style>/* .card{color:#f00} */ .card{color:var(--noche-text)}</style>',
    '<div style="font-size:var(--noche-body-size)"></div>',
  ].join("\n")]));
  fails("noche", inputs([index, "<style>\n.card { color: #f00 }\n</style>"]), index, "color", 2);
  fails("noche", inputs([index, '\n<div style="font-family:Arial"></div>']), index, "font", 2);
});
test("Noche named colors are checked in paint contexts, not ordinary words or token names", () => {
  const stage = root.stage + "/src/scene.ts";
  fails("noche", inputs([css, ".card { color: blue; background: white; }"]), css, "color");
  fails("noche", inputs([stage, 'new Color("blue");']), stage, "color");
  fails("noche", inputs([screen, '<path stroke="RebeccaPurple"/>;']), screen, "color");
  fails("noche", inputs([css, ".card { border: 1px solid var(--edge, navy) }"]), css, "color");
  passes("noche", inputs([ui, ".card { color: blue }"],
    [css, ".card { color: inherit; fill: currentColor; background: url(blue.svg) var(--white) }"],
    [screen, '<span title="white">blue</span>; const selectedColor = 2;']));
});
test("Noche counts distinct HTML actions by screen, including styles on descendants", () => {
  const next = 'style="color:var(--noche-next)"';
  const button = '<button ' + next + '>Go</button>';
  fails("noche", inputs([index, button + "\n" + button]), index, "orange", 2);
  fails("noche", inputs([index, '<style>.advance{background:var(--noche-next)}</style>' +
    '<button class="advance"></button>' + button]), index, "orange");
  fails("noche", inputs([index, '<p ' + next + '>Decoration</p>']), index, "orange");
  passes("noche", inputs([index, '<main><button class="map-disc" ' + next + '>Map</button>' +
    '<button ' + next + '><span ' + next + '>Go</span></button></main>' +
    '<dialog>' + button + '</dialog><section data-screen="next">' + button + '</section>']));
});
test("Noche counts deeply nested JSX paint once per owning control", () => {
  const label = '<span><b style={{color:NocheColors.next}}>Go</b></span>';
  const button = '<button style={{background:NocheColors.next}}>' + label + '</button>';
  passes("noche", inputs([screen, '<main>' + button + '<MapDisc>' + label + '</MapDisc></main>']));
  passes("noche", inputs([screen, '<div role={"button"}>' + label + label + '</div>']));
  fails("noche", inputs([screen, '<main>' + button + '<a>' + label + '</a></main>']), screen, "orange");
  fails("noche", inputs([screen, '<div title="button">' + label + '</div>']), screen, "orange");
});
test("a component wrapper does not turn orange text into a control", () => {
  for (const [wrapper, tag] of [["Screen", "p"], ["Layout", "h1"], ["Card", "span"]]) {
    const content = "<" + tag + " style={{color:NocheColors.next}}>Hi</" + tag + ">";
    fails("noche", inputs([screen, "<" + wrapper + ">" + content + "</" + wrapper + ">"]), screen, "orange");
    passes("noche", inputs([screen, "<" + wrapper + "><NocheButton>" + content + "</NocheButton></" + wrapper + ">"]));
  }
  const label = '<span style={{color:NocheColors.next}}>Go</span>';
  passes("noche", inputs([screen, "<Layout><UI.Link>" + label + "</UI.Link></Layout>"]));
  fails("noche", inputs([screen, "<Layout><Button>" + label + "</Button><Link>" + label + "</Link></Layout>"]),
    screen, "orange");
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
test("motion resets must disable the specific property they target", () => {
  const page = (rule, override) => inputs([css, ".tile{" + rule + "}" +
    "@media(prefers-reduced-motion:reduce){.tile{" + override + "}}"]);
  for (const reset of ["initial", "unset"]) {
    fails("motion", page("animation:fade 1s", "animation-play-state:" + reset), css, "reduced");
    fails("motion", page("transition:opacity 1s", "transition-property:" + reset), css, "reduced");
    passes("motion", page("animation:fade 1s", "animation-name:" + reset));
    passes("motion", page("transition:opacity 1s", "transition-duration:" + reset));
  }
  passes("motion", page("animation:fade 1s", "animation-play-state:paused"));
  passes("motion", page("transition:opacity 1s", "transition-property:none"));
  fails("motion", page("animation:fade 1s", "animation-duration:none"), css, "reduced");
});
test("motion needs proof of a zero duration on every track", () => {
  for (const rule of ["animation: fade 0s, spin var(--duration)",
    "transition: opacity 0s, transform var(--duration)", "animation: spin var(--duration) 0s"])
    fails("motion", inputs([css, ".tile{" + rule + "}"]), css, "reduced");
  passes("motion", inputs([css, ".tile{animation:fade 0s steps(2, end), spin 0ms}"]));
});
test("motion requires a reduction rule that wins the CSS cascade", () => {
  const base = ".tile { animation: fade 1s !important; }";
  fails("motion", inputs([css, base +
    " @media (prefers-reduced-motion: reduce) { * { animation: none !important; } }"]), css, "reduced");
  passes("motion", inputs([css, base +
    " @media (prefers-reduced-motion: reduce) { .tile { animation: none !important; } }"]));
});
test("motion rejects no-preference media disjunctions that allow ungated motion", () => {
  const motionRule = "{ .tile { animation: fade 1s; } }";
  const query = "@media (prefers-reduced-motion: no-preference)";
  passes("motion", inputs([css, query + " and (min-width: 60rem) " + motionRule]));
  fails("motion", inputs([css, query + " or (min-width: 60rem) " + motionRule]), css, "reduced");
  fails("motion", inputs([css, query + ", (min-width: 60rem) " + motionRule]), css, "reduced");
});
test("motion checks HTML style blocks and attributes and ignores comments", () => {
  passes("motion", inputs([index, [
    '<!-- <div style="animation: fade 1s"></div> -->',
    "<style>/* .tile{animation:fade 1s} */",
    "@media (prefers-reduced-motion: no-preference) { .tile { animation: fade 1s; } }</style>",
    '<div style="transition:none"></div>',
  ].join("\n")]));
  fails("motion", inputs([index, "<style>\n.tile { animation: fade 1s; }\n</style>"]), index, "reduced", 2);
  fails("motion", inputs([index, '\n<div style="transition:opacity .2s"></div>']), index, "reduced", 2);
});
test("inline JavaScript follows the same motion and source policies as standalone scripts", () => {
  const page = (code) => inputs([index, '<script type="module">\n' + code + '</script>']);
  const animate = 'document.querySelector("button").animate([{opacity:0},{opacity:1}],1000);';
  fails("motion", page(animate), index, "reduced", 2);
  passes("motion", page('if (!matchMedia("(prefers-reduced-motion: reduce)").matches) ' + animate));
  passes("motion", inputs([index, '<script type="application/json">{"example":"animate()"}</script>' +
    '<script src="external.js">animate()</script><!-- <script>animate()</script> -->']));
  fails("motion", inputs([index, '<script>const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;</script>' +
    '\n<script>if (!reduced) animate()</script>']), index, "reduced", 2);
  fails("noche", page('document.body.style.color = "red";'), index, "red", 2);
  fails("strict", page("// @ts-ignore\nfoo();"), index, "ts-comment", 2);
  fails("release", page('window["__COQUI_" + "QA__"] = true;'), index, "qa-hook", 2);
  passes("release", page("if (import.meta.env.DEV) window.__COQUI_QA__ = true;"));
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
test("pedagogy keeps browser translation disabled in HTML and JSX subtrees", () => {
  passes("pedagogy", inputs([index, html.replace("<body>", '<body translate="no">')],
    [screen, '<section translate="no" />;']));
  fails("pedagogy", inputs([index, html.replace("<body>", '<body translate="yes">')]), index, "translate");
  fails("pedagogy", inputs([screen, '\n<section translate="yes" />;']), screen, "translate", 2);
});
test("pedagogy checks inline script labels separately from HTML text", () => {
  const page = (markup) => inputs([index, html.replace("</body>", markup + "</body>")]);
  fails("pedagogy", page('<button id="speak"></button><script>\ndocument.getElementById("speak").textContent = "I said it";</script>'),
    index, "honor", 2);
  fails("pedagogy", page('<script type="module">node.title = "mi " + "amor"</script>'), index, "pet-name");
  passes("pedagogy", page('<script>/* I said it */ node.title = "Mami";</script><script type="application/json">{"example":"I said it"}</script>'));
});
test("pedagogy checks encoded labels and visible text split by inline markup", () => {
  passes("pedagogy", inputs([index, html.replace("</body>", "<p>Hola, <em>Mami</em>.</p></body>")],
    [screen, '<button aria-label="Say &#105;t" />;']));
  fails("pedagogy", inputs([screen, '<button aria-label="I &#115;aid it" />;']), screen, "honor");
  fails("pedagogy", inputs([index, html.replace("</body>", "<button>I <b>said</b> it</button></body>")]),
    index, "honor");
  fails("pedagogy", inputs([index, html.replace("</body>", "<p>Hola, mi <em>amor</em>.</p></body>")]),
    index, "pet-name");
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
test("release requires the real Vite DEV guard for QA hook assignments", () => {
  const hook = "window.__COQUI_QA__ = createHarness();";
  passes("release", inputs([screen, `if (import.meta.env.DEV) { ${hook} }`]));
  fails("release", inputs([screen, `const DEV = true;\nif (DEV) { ${hook} }`]), screen, "qa-hook", 2);
});
test("release scans Vite config for secret names exposed through define", () => {
  const config = root.app + "/vite.config.ts";
  passes("release", inputs([config, 'export default { define: { API: env.VITE_PUBLIC_API_BASE_URL } };']));
  const diagnostics = runCheck("release", inputs([config,
    'export default {\n  define: { exposed: "prefix VITE_OPENAI_API_KEY", value: "never-display-value" }\n};']), lanes);
  assert.deepEqual(diagnostics.map(({ file, line, rule }) => [file, line, rule]), [[config, 2, "release.secret"]]);
  assert.doesNotMatch(JSON.stringify(diagnostics), /never-display-value/);
});
