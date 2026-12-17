import { readFileSync } from "node:fs";
import ts from "typescript";
import { lineAt } from "./workspace.mjs";

export class QuestInputError extends Error {
  constructor(file, message, line = 1, path = []) {
    super(message);
    this.diagnostic = { file, line, path, rule: "quest.input", message };
  }
}

export function readQuestInput(file) {
  try {
    return { file, text: readFileSync(file, "utf8") };
  } catch (error) {
    throw new QuestInputError(file, error.message);
  }
}

// JSON.parse enforces strict JSON. The AST preserves every value's exact location.
export function parseQuestInput({ file, text }) {
  const tree = ts.parseJsonText(file, text);
  let value;
  try {
    value = JSON.parse(text);
  } catch (error) {
    const offset = tree.parseDiagnostics[0]?.start
      ?? Number(/position (\d+)/u.exec(error.message)?.[1] ?? text.length);
    throw new QuestInputError(file, "Invalid JSON.", lineAt(tree, offset));
  }

  const lines = new Map();
  function index(node, path) {
    lines.set(JSON.stringify(path), lineAt(tree, node.getStart(tree)));
    if (ts.isObjectLiteralExpression(node)) {
      const names = new Set();
      for (const property of node.properties) {
        const key = property.name.text;
        const field = [...path, key];
        if (names.has(key)) {
          throw new QuestInputError(file, "Duplicate JSON property.", lineAt(tree, property.getStart(tree)), field);
        }
        names.add(key);
        index(property.initializer, field);
      }
    } else if (ts.isArrayLiteralExpression(node)) {
      node.elements.forEach((element, i) => index(element, [...path, i]));
    }
  }
  index(tree.statements[0].expression, []);

  return {
    value,
    diagnostic(path, rule, message) {
      let location = path;
      while (location.length && !lines.has(JSON.stringify(location))) location = location.slice(0, -1);
      return { file, line: lines.get(JSON.stringify(location)), path, rule, message };
    },
  };
}

export function formatQuestPath(path) {
  return path.reduce((result, part) => {
    if (typeof part === "number") return result + "[" + part + "]";
    if (/^[a-z_$][\w$]*$/iu.test(part)) return result ? result + "." + part : part;
    return result + "[" + JSON.stringify(part) + "]";
  }, "") || "(root)";
}

export function formatQuestDiagnostic({ file, line, path, rule, message }) {
  return file + ":" + line + " [" + rule + "] " + formatQuestPath(path) + " " + message;
}
