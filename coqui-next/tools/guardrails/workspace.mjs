import path from "node:path";
import ts from "typescript";
import { htmlTokens } from "./markup.mjs";

export const script = /\.[cm]?[jt]sx?$/i;
const packageManifest = /(?:^|\/)package\.json$/;
const outputs = new Set(["dist", "build", "coverage", ".vite", "playwright-report", "test-results"]);
export const within = (file, dir) => file === dir || file.startsWith(dir + "/");
export const record = (value) => value !== null && typeof value === "object" && !Array.isArray(value);

export function physicalLines(text) {
  if (!text) return 0;
  return text.split(/\r\n|\n|\r/).length - Number(/[\r\n]$/.test(text));
}

export function outputRoot(file) {
  const parts = file.split("/");
  const depth = parts[0] === "packages" ? 3 : 2;
  if (!["packages", "apps", "assets", "services", "tools", "e2e"].includes(parts[0])) return undefined;
  return outputs.has(parts[depth]) ? parts.slice(0, depth + 1).join("/") : undefined;
}

export function excluded(file, release = false) {
  if (file.split("/").includes("node_modules")) return true;
  if (within(file, "apps/coqui/android") || within(file, "apps/coqui/ios")) return true;
  const output = outputRoot(file);
  return Boolean(output && !(release && /\/(?:build|dist)$/.test(output)));
}

export function production(file, owner) {
  const local = owner ? file.slice(owner.length + 1) : file;
  if (within(local, "src")) return true;
  const parts = local.split("/");
  return !["test", "tests", "__tests__", "dev", "e2e", "fixtures", "scripts"].includes(parts[0])
    && !/\.(?:test|spec|config|dev|stories)\.[cm]?[jt]sx?$/i.test(local);
}

export function diagnostic(file, line, rule, message) {
  return { file, line, rule, message };
}

function matchesRoot(root, pattern) {
  const parts = pattern.split("/");
  const segments = root.split("/");
  return parts.length === segments.length && parts.every((part, index) =>
    part === "*" || part === segments[index]);
}

export function workspace(files, metadata, emit) {
  const roots = new Map();
  const names = new Map();
  const manifests = new Map();
  const definition = metadata?.workspaces?.next;
  const validDefinition = definition?.root === "coqui-next/" && definition.package_kind === "ts_package"
    && Array.isArray(definition.package_roots) && definition.package_roots.length > 0
    && definition.package_roots.every((pattern) =>
      /^coqui-next\/(?:[\w-]+\/)*(?:[\w-]+|\*)$/.test(pattern));
  const laneError = (message) => emit("tools/lanes.json", 1, "lanes.metadata", message);
  if (!validDefinition || !record(metadata?.lanes)) {
    laneError("Expected coqui-next workspace and its package lanes.");
  } else {
    for (const [lane, entry] of Object.entries(metadata.lanes)) {
      if (entry?.kind !== definition.package_kind) continue;
      const [pattern] = Array.isArray(entry.paths) ? entry.paths : [];
      const root = typeof pattern === "string" && pattern.startsWith(definition.root)
        && pattern.endsWith("/**") ? pattern.slice(definition.root.length, -3) : undefined;
      if (entry.paths?.length !== 1 || !root || !/^[\w-]+(?:\/[\w-]+)*$/.test(root)
          || !definition.package_roots.some((candidate) => matchesRoot(definition.root + root, candidate))) {
        laneError(`${lane} must own exactly one registered package root.`);
      } else if ([...roots.keys()].some((other) => within(root, other) || within(other, root))) {
        laneError(`${lane} overlaps another package lane at ${root}.`);
      } else {
        roots.set(root, lane);
      }
    }
    if (!roots.size) laneError("No package lanes are registered.");
  }

  const owner = (file) => [...roots.keys()].find((root) => within(file, root));
  for (const [file, text] of files) {
    if (script.test(file) && /^(?:packages|apps|services|assets|tools|e2e)\//.test(file) && !owner(file))
      emit(file, 1, "lanes.owner", "Source has no registered package lane.");
    if (!packageManifest.test(file)) continue;
    const dir = path.posix.dirname(file);
    if (dir !== "." && !roots.has(dir)) {
      emit(file, 1, "lanes.owner", owner(dir) ? "Nested package manifests are forbidden." :
        "Package manifest has no registered lane.");
      continue;
    }
    try {
      const manifest = JSON.parse(text);
      if (!record(manifest) || typeof manifest.name !== "string" || !manifest.name) {
        emit(file, 1, "lanes.manifest", "Package manifest requires a name.");
        continue;
      }
      if (names.has(manifest.name)) {
        emit(file, 1, "lanes.name", `Package name is already registered by ${names.get(manifest.name)}.`);
      } else {
        names.set(manifest.name, dir);
      }
      manifests.set(dir, manifest);
    } catch {
      emit(file, 1, "lanes.manifest", "Invalid package manifest JSON.");
    }
  }
  return { files, roots, names, manifests, owner };
}

export function source(file, text, emit, kind) {
  const tree = ts.createSourceFile(file, text, ts.ScriptTarget.Latest, true, kind);
  for (const error of tree.parseDiagnostics) {
    emit(file, lineAt(tree, error.start ?? 0), "source.syntax", "Cannot parse source.");
  }
  return tree;
}

// Each script gets its own scope. Keep the HTML file as the importer and
// preserve its line numbers without treating markup as executable source.
export function* scriptTrees(files, emit, { moduleSources = false } = {}) {
  for (const [file, text] of files) {
    if (script.test(file)) {
      yield [file, source(file, text, emit)];
      continue;
    }
    if (!/\.html$/i.test(file)) continue;
    for (const token of htmlTokens(text)) {
      let code = token.script;
      if (moduleSources && token.tag === "script" && token.attributes.has("src")
          && token.attributes.get("type")?.trim().toLowerCase() === "module") {
        const src = token.attributes.get("src").trim();
        // Vite resolves the app entry's /src/ against the app root.
        const spec = file === "apps/coqui/index.html" && src.startsWith("/src/") ? "." + src : src;
        code = "import " + JSON.stringify(spec) + ";";
      }
      if (code === undefined) continue;
      const before = text.slice(0, token.offset).split(/\r\n?|\n/).length - 1;
      yield [file, source(file, "\n".repeat(before) + code, emit, ts.ScriptKind.JS)];
    }
  }
}

export function lineAt(tree, offset) {
  return tree.getLineAndCharacterOfPosition(offset).line + 1;
}

export function walk(node, visit) {
  visit(node);
  ts.forEachChild(node, (child) => walk(child, visit));
}

export function unwrap(node) {
  while (node && (ts.isParenthesizedExpression(node) || ts.isAsExpression(node)
    || ts.isTypeAssertionExpression(node) || ts.isNonNullExpression(node) || ts.isSatisfiesExpression(node)))
    node = node.expression;
  return node;
}

// The fold handles literal string expressions only. Source code is never evaluated.
export function folded(node, depth = 0) {
  node = unwrap(node);
  if (!node || depth > 64) return undefined;
  if (ts.isStringLiteralLike(node)) return node.text;
  if (ts.isBinaryExpression(node) && node.operatorToken.kind === ts.SyntaxKind.PlusToken) {
    const left = folded(node.left, depth + 1);
    const right = folded(node.right, depth + 1);
    return left === undefined || right === undefined ? undefined : left + right;
  }
  if (ts.isTemplateExpression(node)) {
    let text = node.head.text;
    for (const { expression, literal } of node.templateSpans) {
      const value = folded(expression, depth + 1);
      if (value === undefined) return undefined;
      text += value + literal.text;
    }
    return text;
  }
  return undefined;
}

export function propertyName(node) {
  if (!node) return undefined;
  if (ts.isIdentifier(node)) return node.text;
  return folded(ts.isComputedPropertyName(node) ? node.expression : node);
}

export function memberName(node) {
  if (!node) return undefined;
  if (ts.isPropertyAccessExpression(node)) return node.name.text;
  if (ts.isElementAccessExpression(node)) return folded(node.argumentExpression);
  if (ts.isIdentifier(node)) return node.text;
  return undefined;
}
