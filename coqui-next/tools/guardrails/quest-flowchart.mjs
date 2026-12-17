import process from "node:process";
import { parseArgs } from "node:util";
import { formatQuestDiagnostic, parseQuestInput, QuestInputError, readQuestInput } from "./quest-input.mjs";

const usage = "Usage: node quest-flowchart.mjs [--source] <quest.json>";

// Mermaid numeric entities keep data out of the diagram syntax. Only our own <br/> tags
// introduce line breaks. This also keeps fenced Markdown safe around arbitrary HUD text.
function label(text) {
  return text.replace(/[\p{Cc}\p{Zl}\p{Zp}]+/gu, " ")
    .replace(/[^\p{L}\p{M}\p{N}\p{Extended_Pictographic} ,.!?_-]/gu, (char) => "#" + char.codePointAt(0) + ";");
}

function triggerLabel(trigger) {
  switch (trigger.kind) {
    case "tap": return "tap " + trigger.entityId;
    case "talkTo": return "talkTo " + trigger.npcId;
    case "giveProp": return "giveProp " + trigger.propId + " to " + trigger.npcId;
    case "useDoor": return "useDoor " + trigger.doorId;
    case "enterRoom": return "enterRoom " + trigger.roomId;
    default: throw new Error("Unknown quest trigger kind " + JSON.stringify(trigger.kind) + ".");
  }
}

function conditionLabel(condition) {
  switch (condition.kind) {
    case "questCompleted": return "questCompleted " + condition.questId;
    case "flag": return "flag " + condition.flag + " = " + condition.value;
    case "holdingProp": return "holdingProp " + condition.propId;
    case "doorUnlocked": return "doorUnlocked " + condition.doorId;
    default: throw new Error("Unknown quest condition kind " + JSON.stringify(condition.kind) + ".");
  }
}

function stepLabel(step) {
  const vocab = new Set(step.lines.flatMap((line) => line.vocabIds));
  for (const effect of step.effects) {
    if (effect.kind === "teachVocab") vocab.add(effect.vocabId);
  }
  const lines = [step.stepId + " · " + step.targetEntityId, step.hudPrompt];
  if (step.preconditions.length) lines.push("Requires: " + step.preconditions.map(conditionLabel).join(", "));
  if (vocab.size) lines.push("Vocab: " + [...vocab].join(", "));
  return lines.map(label).join("<br/>");
}

/** Build a deterministic Mermaid diagram from a QF02 DeclarativeQuest. */
export function questFlowchart(quest) {
  const graph = ["flowchart TD"];
  const rooms = new Map([[quest.startRoomId, ['    start["Start ' + label(quest.questId) + '"]']]]);
  if (!quest.steps.length) throw new Error("A quest needs at least one step.");
  quest.steps.forEach((step, i) => {
    if (!rooms.has(step.targetRoomId)) rooms.set(step.targetRoomId, []);
    rooms.get(step.targetRoomId).push('    step_' + i + '["' + stepLabel(step) + '"]');
  });
  let roomIndex = 0;
  for (const [id, nodes] of rooms) {
    graph.push('  subgraph room_' + roomIndex + '["Room ' + label(id) + '"]', ...nodes, "  end");
    roomIndex += 1;
  }
  graph.push('  complete["Complete"]');
  quest.prerequisites.forEach((id, i) => {
    graph.push('  prerequisite_' + i + '["Prerequisite ' + label(id) + '"] -.-> start');
  });
  graph.push("  start --> step_0");
  quest.steps.forEach((step, i) => {
    const target = i + 1 === quest.steps.length ? "complete" : "step_" + (i + 1);
    graph.push('  step_' + i + ' -->|"' + label(triggerLabel(step.trigger)) + '"| ' + target);
  });
  return graph.join("\n") + "\n";
}

/** Wrap the diagram for a GitHub pull request or step summary. */
export function questFlowchartMarkdown(quest) {
  const fence = "```";
  return fence + "mermaid\n" + questFlowchart(quest) + fence + "\n";
}

function main() {
  let file = "quest-flowchart.mjs";
  try {
    const { values, positionals } = parseArgs({
      options: { source: { type: "boolean" }, help: { type: "boolean" } },
      allowPositionals: true,
    });
    if (values.help) {
      process.stdout.write(usage + "\n");
      return;
    }
    if (positionals.length !== 1) throw new Error(usage);
    [file] = positionals;
    const { value } = parseQuestInput(readQuestInput(file));
    process.stdout.write(values.source ? questFlowchart(value) : questFlowchartMarkdown(value));
  } catch (error) {
    const { diagnostic } = error instanceof QuestInputError ? error : new QuestInputError(file, error.message);
    process.stderr.write(formatQuestDiagnostic(diagnostic) + "\n");
    process.exitCode = 2;
  }
}

if (process.argv[1] === import.meta.filename) main();
