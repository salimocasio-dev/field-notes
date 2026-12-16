import path from "node:path";
import ts from "typescript";
import { record, within } from "./workspace.mjs";

const posix = path.posix;
const configName = /(?:^|\/)tsconfig(?:\.[^/]+)?\.json$/;
export const unsafePath = (value) => /^(?:[a-z][\w+.-]*:|\/)/i.test(value)
  || /[\\%]/u.test(value) || [...value].some((character) => character.charCodeAt(0) < 32)
  || value.split("/").includes("node_modules");
export const outsideWorkspace = (file) => file === ".." || file.startsWith("../");

const strictFlags = [
  "strict", "strictNullChecks", "strictBindCallApply", "strictFunctionTypes", "strictPropertyInitialization",
  "strictBuiltinIteratorReturn", "noImplicitAny", "noImplicitThis", "useUnknownInCatchVariables",
  "alwaysStrict", "noUncheckedIndexedAccess", "exactOptionalPropertyTypes", "noImplicitOverride",
  "noFallthroughCasesInSwitch", "isolatedModules", "verbatimModuleSyntax", "noImplicitReturns",
  "noPropertyAccessFromIndexSignature", "noUncheckedSideEffectImports", "noUnusedLocals",
  "noUnusedParameters", "forceConsistentCasingInFileNames",
];

export function readConfigs(workspace, emit, strict = false) {
  const { files, owner } = workspace;
  const cache = new Map();
  const active = new Set();
  const configs = new Map();

  function load(file) {
    const report = (message) => emit(file, 1, strict ? "strict.config" : "boundaries.tsconfig", message);
    if (active.has(file)) {
      report("Cyclic TypeScript config inheritance.");
      return {};
    }
    if (cache.has(file)) return cache.get(file);
    active.add(file);
    const { config, error } = ts.parseConfigFileTextToJson(file, files.get(file));
    let options = {};
    if (error || !record(config) || (config.compilerOptions !== undefined && !record(config.compilerOptions))) {
      report("Invalid TypeScript config.");
    } else {
      const parents = [config.extends ?? []].flat();
      for (const parent of parents) {
        if (typeof parent !== "string" || !parent.startsWith(".") || unsafePath(parent)) {
          report("TypeScript config inheritance must be a local, checkable path.");
          continue;
        }
        const resolved = posix.join(posix.dirname(file), parent);
        const target = [resolved, resolved + ".json", posix.join(resolved, "tsconfig.json")]
          .find((candidate) => files.has(candidate));
        const targetOwner = target && owner(target);
        if (!target || outsideWorkspace(target) || (targetOwner && targetOwner !== owner(file))) {
          report("TypeScript config inheritance must stay in the package or use a workspace config.");
        } else {
          options = { ...options, ...load(target) };
        }
      }
      for (const [key, value] of Object.entries(config.compilerOptions ?? {})) {
        options[key] = { file, value };
        if (strict && (
          (strictFlags.includes(key) && value !== true)
          || (["noCheck", "allowUnreachableCode", "allowUnusedLabels"].includes(key) && value !== false)
        )) report(`Compiler option ${key} weakens the workspace checks.`);
      }
    }
    active.delete(file);
    cache.set(file, options);
    return options;
  }

  for (const [file] of files) {
    if (!configName.test(file)) continue;
    const options = load(file);
    if (strict && options.strict?.value !== true) {
      emit(file, 1, "strict.config", "TypeScript config must enable or inherit strict mode.");
    }
    configs.set(file, options);
  }
  return configs;
}

function aliasTarget(base, target, root, owner) {
  if (typeof target !== "string" || !target || unsafePath(target)) return undefined;
  const file = path.posix.join(base, target);
  if (outsideWorkspace(file) || owner(file) !== root) return undefined;
  // A wildcard can add segments. It must follow the package root without subsequent traversal.
  const firstWildcard = target.indexOf("*");
  if (firstWildcard >= 0 && (!within(path.posix.join(base, target.slice(0, firstWildcard)), root ?? ".")
    || /(?:^|\/)\.\.(?:\/|$)/.test(target.slice(firstWildcard)))) return undefined;
  return file;
}

export function checkAliases(workspace, emit) {
  const configs = readConfigs(workspace, emit);
  const aliases = [];
  for (const [file, options] of configs) {
    const report = (message) => emit(file, 1, "boundaries.alias", message);
    const root = workspace.owner(file);
    const baseUrl = options.baseUrl;
    let base;
    if (baseUrl) {
      base = aliasTarget(posix.dirname(baseUrl.file), baseUrl.value, root, workspace.owner);
      if (!base || baseUrl.value.includes("*")) report("baseUrl must resolve inside its package.");
    }
    if (options.paths) {
      const paths = options.paths.value;
      if (!record(paths)) {
        report("TypeScript paths must be a record of static mappings.");
        continue;
      }
      const from = base ?? posix.dirname(options.paths.file);
      for (const targets of Object.values(paths)) {
        if (!Array.isArray(targets) || !targets.length ||
          targets.some((target) => !aliasTarget(from, target, root, workspace.owner))) {
          report("TypeScript paths must resolve inside their package.");
        }
      }
    }
    for (const key of ["rootDirs", "typeRoots"]) {
      const option = options[key];
      if (option && (!Array.isArray(option.value) || option.value.some((target) =>
        !aliasTarget(posix.dirname(option.file), target, root, workspace.owner)))) {
        report(`TypeScript ${key} must resolve inside its package.`);
      }
    }
    aliases.push({ dir: posix.dirname(file), root, base, paths: options.paths });
  }
  return aliases;
}

export function resolveAliases(spec, file, root, aliases, workspace) {
  const matching = aliases.filter(({ dir, root: scope }) => (dir === "." || root === scope)
    && (dir === "." || within(file, dir)));
  const targets = new Set();
  let declared = false;
  for (const { base, paths } of matching) {
    if (base && workspace.owner(posix.join(base, spec)) !== root
      && [...workspace.files.keys()].some((candidate) => within(candidate, posix.join(base, spec))
        || candidate.startsWith(posix.join(base, spec) + "."))) targets.add(posix.join(base, spec));
    if (!record(paths?.value)) continue;
    for (const [key, values] of Object.entries(paths.value)) {
      const [prefix, suffix] = key.split("*");
      if (suffix === undefined ? key !== spec : !spec.startsWith(prefix) || !spec.endsWith(suffix)) continue;
      declared = true;
      if (!Array.isArray(values)) continue;
      for (const target of values) {
        if (typeof target !== "string") continue;
        const substitution = suffix === undefined ? "" : spec.slice(prefix.length, spec.length - suffix.length);
        if (substitution.split("/").includes("..") || unsafePath(substitution)) {
          targets.add(undefined);
        } else {
          targets.add(posix.join(base ?? posix.dirname(paths.file), target.replace("*", () => substitution)));
        }
      }
    }
  }
  const resolved = [...targets];
  return { declared, targets: resolved, escapes: resolved.some((target) => !target || outsideWorkspace(target)
    || workspace.owner(target) !== root) };
}
