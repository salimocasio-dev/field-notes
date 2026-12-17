import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import process from "node:process";
import { test } from "node:test";
import { fileURLToPath, URL } from "node:url";
import { JSDOM } from "jsdom";
import { questFlowchart, questFlowchartMarkdown } from "../quest-flowchart.mjs";
import { questFixture } from "./quest-fixture.mjs";

test("chart shows prerequisites, rooms, ordered transition triggers and both sources of vocabulary", () => {
  const quest = questFixture();
  const source = questFlowchart(quest);
  assert.equal(questFlowchart(questFixture()), source);
  assert.ok(source.startsWith('flowchart TD\n  subgraph room_0["Room kitchen"]'));
  assert.match(source, /start\["Start fetchCup"\]/u);
  assert.match(source, /Requires#58; flag started #61; false/u);
  assert.match(source, /Vocab#58; taza, llave/u);
  assert.match(source, /subgraph room_1\["Room porch"\]/u);
  assert.match(source, /prerequisite_0\["Prerequisite aFirstVisit"\] -.-> start/u);
  assert.ok(source.includes('start --> step_0\n  step_0 -->|"talkTo mama"| step_1\n  step_1 -->|"enterRoom porch"| complete'));
  assert.equal(questFlowchartMarkdown(quest), "\x60\x60\x60mermaid\n" + source + "\x60\x60\x60\n");
});

test("all trigger and condition variants expose their meaningful IDs", () => {
  const quest = questFixture();
  const start = quest.steps[0];
  start.preconditions = [
    { kind: "questCompleted", questId: "warmUp" },
    { kind: "holdingProp", propId: "cup" },
    { kind: "doorUnlocked", doorId: "frontDoor" },
  ];
  quest.steps.push(
    { ...start, stepId: "give", trigger: { kind: "giveProp", propId: "cup", npcId: "mama" } },
    { ...start, stepId: "tap", trigger: { kind: "tap", entityId: "mama" } },
    { ...start, stepId: "door", targetEntityId: "frontDoor", trigger: { kind: "useDoor", doorId: "frontDoor" } },
  );
  const source = questFlowchart(quest);
  assert.match(source, /questCompleted warmUp, holdingProp cup, doorUnlocked frontDoor/u);
  assert.match(source, /step_2 -->\|"giveProp cup to mama"\| step_3/u);
  assert.match(source, /step_3 -->\|"tap mama"\| step_4/u);
  assert.match(source, /step_4 -->\|"useDoor frontDoor"\| complete/u);
});

test("Mermaid parses and renders hostile labels as text while preserving Unicode", async (t) => {
  const dom = new JSDOM("<!doctype html>");
  for (const name of ["window", "document", "Element", "CSSStyleSheet"]) {
    globalThis[name] = name === "window" ? dom.window : dom.window[name];
  }
  t.after(() => {
    dom.window.close();
    for (const name of ["window", "document", "Element", "CSSStyleSheet"]) delete globalThis[name];
  });
  // jsdom provides the DOM, but does not perform SVG layout.
  dom.window.SVGElement.prototype.getBBox = () => ({ x: 0, y: 0, width: 50, height: 50 });
  dom.window.SVGElement.prototype.getComputedTextLength = () => 50;

  const { default: mermaid } = await import("mermaid");
  mermaid.initialize({ startOnLoad: false, securityLevel: "strict" });
  const quest = questFixture();
  quest.startRoomId = quest.steps[0].targetRoomId = 'Área 🐸 | "end"';
  quest.questId = "quest | <em>niñez</em>";
  quest.prerequisites = ["prereq #lt; \\ hello"];
  quest.steps[0].hudPrompt = 'Pulsa "sí" | <img src=x>\n\x60\x60\x60 \u2028 %%{end}%%';
  quest.steps[0].lines[0].vocabIds = ["café | {{end}}"];
  quest.steps[1].targetRoomId = quest.steps[1].trigger.roomId = 'porch | \x60\x60\x60 " & <iframe>';
  const source = questFlowchart(quest);
  assert.doesNotMatch(source, /[\x60\u2028]|<img|<iframe|%%\{/u);
  assert.match(source, /Área 🐸 #124; #34;end#34;/u);
  assert.match(source, /Pulsa #34;sí#34; #124; #60;img src#61;x#62;/u);
  assert.equal((await mermaid.parse(source)).diagramType, "flowchart-v2");

  const { svg } = await mermaid.render("questFlowchartTest", source);
  const rendered = dom.window.document.createElement("div");
  rendered.innerHTML = svg;
  assert.equal(rendered.querySelector("img, iframe, em"), null);
  assert.match(rendered.textContent, /<img src=x>/u);
  assert.match(rendered.textContent, /niñez/u);
});

test("flowchart CLI emits fenced Markdown or raw Mermaid source without other output", (t) => {
  const cwd = mkdtempSync(join(tmpdir(), "coqui-quest-flow-"));
  t.after(() => rmSync(cwd, { recursive: true, force: true }));
  const cli = fileURLToPath(new URL("../quest-flowchart.mjs", import.meta.url));
  const quest = questFixture();
  writeFileSync(join(cwd, "quest.json"), JSON.stringify(quest));
  const run = (...options) => spawnSync(process.execPath, [cli, ...options, "quest.json"], { cwd, encoding: "utf8" });
  assert.equal(run().stdout, questFlowchartMarkdown(quest));
  assert.equal(run("--source").stdout, questFlowchart(quest));
  writeFileSync(join(cwd, "quest.json"), "{");
  const invalid = run();
  assert.equal(invalid.status, 2);
  assert.match(invalid.stderr, /^quest\.json:1 \[quest\.input\]/u);
});
