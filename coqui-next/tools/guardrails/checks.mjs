import { boundaries } from "./boundaries.mjs";
import { motion } from "./motion.mjs";
import { noche } from "./noche.mjs";
import { pedagogy } from "./pedagogy.mjs";
import { release } from "./release.mjs";
import { strict } from "./strict.mjs";
import { diagnostic, excluded, physicalLines, production, workspace } from "./workspace.mjs";

function size({ files, owner }, emit) {
  for (const [file, text] of files) {
    if (!/\.(?:[cm]?ts|tsx)$/i.test(file) || !production(file, owner(file))) continue;
    const count = physicalLines(text);
    if (count > 1500) emit(file, 1501, "size.limit", `File has ${count} physical lines. The limit is 1500.`);
  }
}

const commands = new Map(Object.entries({
  boundaries, lanes() {}, strict, size, noche, motion, pedagogy, release,
}));

export const checkNames = [...commands.keys()];

export function runCheck(name, sources, lanes, directories = []) {
  const check = commands.get(name);
  if (!check) throw new Error("Unknown guardrail check.");
  const found = new Map();
  const emit = (file, line, rule, message) =>
    found.set(JSON.stringify([file, line, rule, message]), diagnostic(file, line, rule, message));
  const files = new Map([...sources].filter(([file]) => !excluded(file, name === "release"))
    .sort(([left], [right]) => left < right ? -1 : left > right ? 1 : 0));
  check(workspace(files, lanes, emit), emit, directories);
  return [...found.values()].sort((left, right) =>
    (left.file < right.file ? -1 : left.file > right.file ? 1 : 0) || left.line - right.line);
}
