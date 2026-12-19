import path from "node:path";
import ts from "typescript";
import { htmlStyles } from "./markup.mjs";
import { townBorderManifest, townBorders } from "./town-borders.mjs";
import { checkAliases, outsideWorkspace, resolveAliases, unsafePath } from "./tsconfig.mjs";
import { folded, lineAt, memberName, record, scriptTrees, unwrap, walk } from "./workspace.mjs";

const posix = path.posix;
const feature = (root) => root?.startsWith("packages/features/");
const lowerLayer = (root) => /^packages\/(?:core|rendering)\//.test(root ?? "");
const townStage = "packages/rendering/town-stage";
const testingPackage = "@coqui/testing";
const dependencyAlias = /^(?:npm:|workspace:)((?:@[\w.-]+\/)?[a-z][\w./-]*)(?:@.*)?$/i;
const rawHtml = new Set([["dangerously", "SetInnerHTML"].join(""), ["__", "html"].join("")]);

function withoutResourceSuffix(spec) {
  const start = spec.startsWith("#") ? 1 : 0;
  const suffix = spec.slice(start).search(/[?#]/);
  return suffix < 0 ? spec : spec.slice(0, start + suffix);
}

const packageName = (spec) => spec.split("/").slice(0, spec.startsWith("@") ? 2 : 1).join("/");

function testingUse(file, from, report) {
  const local = from ? file.slice(from.length + 1) : file;
  if (!/^(?:test|dev)\//.test(local) && !/\.(?:test|spec)\..+$/.test(posix.basename(local))) {
    report("testing", "Use @coqui/testing only in test/**, dev/**, *.test.* or *.spec.* files.");
  }
}

function checkTestingSpecifier(spec, from, file, workspace, report, mapped = false) {
  const name = packageName(spec);
  if (name !== testingPackage && ![from, "."].some((dir) => {
    const value = workspace.manifests.get(dir)?.devDependencies?.[name];
    return typeof value === "string" && dependencyAlias.exec(value)?.[1] === testingPackage;
  })) return;
  if (spec !== name && (mapped || name !== testingPackage))
    report("deep", "Use the public @coqui package name.");
  testingUse(file, from, report);
}

function validSpecifier(spec, from, file, workspace, report, { glob = false } = {}) {
  // Vite resource queries and fragments do not change the package being loaded.
  if (!glob && !spec.startsWith("#")) spec = spec.split(/[?#]/, 1)[0];
  if (!spec || unsafePath(spec) && !spec.startsWith("node:")) {
    report("path", "Absolute, file URL, encoded and node_modules module paths are forbidden.");
    return;
  }
  if (spec.startsWith(".")) {
    const clean = spec;
    const target = posix.join(posix.dirname(file), clean);
    const wildcard = clean.search(/[*?{}[\]]/);
    if (outsideWorkspace(target) || workspace.owner(target) !== from) {
      report("relative", "A relative module path must stay inside its package and the workspace.");
    } else if (glob && (wildcard >= 0 && (!from
        || workspace.owner(posix.join(posix.dirname(file), clean.slice(0, wildcard))) !== from
        || /(?:^|\/)\.\.(?:\/|$)/.test(clean.slice(wildcard)))
        || /[{}]/.test(clean))) {
      report("relative", "Glob expansion must stay inside its package.");
    }
    return;
  }
  if (glob) {
    report("relative", "Glob patterns must be relative to the importing package.");
    return;
  }
  if (/(?:^|\/)\.\.(?:\/|$)/.test(spec) || spec.split("/").includes("node_modules")) {
    report("path", "Module paths cannot traverse directories or node_modules.");
    return;
  }
  if (/^(?:@react-three|react-three-fiber)(?:\/|$)/.test(spec))
    report("r3f", "React Three Fiber is forbidden.");
  if (from === townStage && /^(?:@types\/)?react(?:-dom|-reconciler|-is)?(?:\/|$)/.test(spec))
    report("town-stage", "town-stage must stay free of React.");
  if (/^@coqui\/[^/]+\//.test(spec))
    report("deep", "Use the public @coqui package name.");
  const name = packageName(spec);
  const to = workspace.names.get(name);
  if (name !== spec && to && to !== ".") report("deep", "Use the public workspace package name.");
  if ((feature(from) || lowerLayer(from)) &&
    (feature(to) || to === "apps/coqui" || /^@coqui\/feature-/.test(name) || name === "@coqui/app")) {
    report("layers", "Core, rendering and feature packages cannot import a feature or the app.");
  }
}

function targetsOf(value) {
  if (typeof value === "string" || value === null) return [value];
  if (Array.isArray(value)) return value.flatMap(targetsOf);
  if (record(value)) return Object.values(value).flatMap(targetsOf);
  return [undefined];
}

function packageImportTargets(imports, spec) {
  if (!record(imports)) return undefined;
  if (!spec.includes("*") && Object.hasOwn(imports, spec)) return targetsOf(imports[spec]);
  let match;
  for (const [key, value] of Object.entries(imports)) {
    const [prefix, suffix, extra] = key.split("*");
    if (suffix === undefined || extra !== undefined || spec.length < prefix.length + suffix.length
        || !spec.startsWith(prefix) || !spec.endsWith(suffix)) continue;
    // The longest prefix wins, with the longest pattern breaking ties.
    if (match && (prefix.length < match.prefix || (prefix.length === match.prefix && key.length <= match.length)))
      continue;
    match = { prefix: prefix.length, length: key.length, value,
      substitution: spec.slice(prefix.length, spec.length - suffix.length) };
  }
  return match && targetsOf(match.value).map((target) =>
    typeof target === "string" ? target.replaceAll("*", () => match.substitution) : target);
}

const dependencyGroups = ["dependencies", "devDependencies", "peerDependencies", "optionalDependencies"];

// Every specifier a module path can load: itself, its package #imports targets
// and the npm:/workspace: aliases that the package or root manifest declares.
function moduleTargets(spec, from, workspace) {
  const dir = from ?? ".";
  const specs = [spec];
  if (spec.startsWith("#")) {
    const clean = withoutResourceSuffix(spec);
    const spellings = clean === spec ? [spec] : [clean, spec];
    const imports = workspace.manifests.get(dir)?.imports;
    for (const spelling of spellings) {
      for (const target of packageImportTargets(imports, spelling) ?? [])
        if (typeof target === "string") specs.push(withoutResourceSuffix(target));
    }
  }
  const targets = [];
  for (const target of specs) {
    const bare = withoutResourceSuffix(target);
    targets.push(bare);
    if (bare.startsWith(".") || bare.startsWith("#")) continue;
    const name = packageName(bare);
    for (const owner of new Set([dir, "."])) {
      const manifest = workspace.manifests.get(owner);
      for (const group of dependencyGroups) {
        const value = record(manifest?.[group]) && Object.hasOwn(manifest[group], name) ? manifest[group][name] : undefined;
        const alias = typeof value === "string" ? dependencyAlias.exec(value)?.[1] : undefined;
        if (alias) targets.push(alias + bare.slice(name.length));
      }
    }
  }
  return targets;
}

function checkManifest(file, from, manifest, workspace, report) {
  if (from?.startsWith("packages/") || manifest.exports !== undefined) {
    const exports = manifest.exports;
    const entry = record(exports) && Object.hasOwn(exports, ".") ? exports["."] : exports;
    const entries = targetsOf(entry);
    if (!entries.length || entries.every((value) => value === null)
      || entries.some((value) => value !== "./src/index.ts" && value !== null)
      || (record(exports) && Object.keys(exports).some((key) => key.startsWith(".") && key !== "."))
      || (record(exports) && Object.hasOwn(exports, ".") && Object.keys(exports).length !== 1)
      || !workspace.files.has(posix.join(posix.dirname(file), "src/index.ts"))
      || ["main", "module", "types", "typings", "browser"].some((key) => manifest[key] !== undefined
        && manifest[key] !== "./src/index.ts") || manifest.typesVersions !== undefined) {
      report("exports", "Libraries must expose only their public ./src/index.ts entry point.");
    }
  }
  for (const group of dependencyGroups) {
    if (manifest[group] === undefined) continue;
    if (!record(manifest[group])) {
      report("dependency", `Invalid ${group} record.`);
      continue;
    }
    for (const [name, value] of Object.entries(manifest[group])) {
      validSpecifier(name, from, file, workspace, report);
      const alias = typeof value === "string" ? dependencyAlias.exec(value)?.[1] : undefined;
      if (group !== "devDependencies" && (name === testingPackage || alias === testingPackage))
        report("testing", `Declare @coqui/testing only in devDependencies, never in ${group}.`);
      if (typeof value !== "string" || /^(?:file:|link:|\.\.?[/\\]|\/|[a-z]:[/\\])/i.test(value)) {
        report("dependency", "Use a named dependency in place of a filesystem dependency.");
        continue;
      }
      if (alias) validSpecifier(alias, from, file, workspace, report);
      townBorderManifest(from, group, name, alias, report);
      if (value.startsWith("npm:") && !alias)
        report("dependency", "Dependency aliases must use a package name.");
      if (/^workspace:[./\\]/.test(value) || (/^workspace:/.test(value) && !alias
          && !/^workspace:(?:\*|\^|~|[~^]?\d[\w.+-]*)$/.test(value))) {
        report("dependency", "Workspace dependencies must use a package name.");
      }
    }
  }
  if (manifest.imports === undefined) return;
  if (!record(manifest.imports)) {
    report("alias", "Package imports must be a record of static mappings.");
    return;
  }
  for (const [key, value] of Object.entries(manifest.imports)) {
    const targets = targetsOf(value);
    if (!key.startsWith("#") || !targets.length) report("alias", "Invalid package imports mapping.");
    for (const target of targets) {
      if (target === null) continue;
      if (typeof target !== "string" || target.startsWith("#")
          || (target.startsWith(".") && (!target.startsWith("./") || target.split("/").includes("..")))) {
        report("alias", "Package import targets must be inspectable and stay within the package.");
      } else {
        validSpecifier(target, from, file, workspace, report);
        townBorderManifest(from, "imports", target, undefined, report);
      }
    }
  }
}

function isMeta(node) {
  return node && ts.isMetaProperty(node) && node.keywordToken === ts.SyntaxKind.ImportKeyword
    && node.name.text === "meta";
}

function checkCssImports(css, report) {
  // Skip quoted content and comments. @import accepts both strings and url(...).
  const cleaned = css.replace(/\/\*[\s\S]*?(?:\*\/|$)|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'/g,
    (text) => text.startsWith("/*") ? text.replace(/[^\r\n]/g, " ") : text);
  const tokens = /"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|@import\b\s*(?:url\(\s*)?(?:"([^"]*)"|'([^']*)'|([^\s);]+))/gi;
  for (const match of cleaned.matchAll(tokens)) {
    if (match[0].startsWith("@")) report(match.index, match[1] ?? match[2] ?? match[3]);
  }
}

function moduleLoader(node) {
  const name = memberName(node);
  if (name === "require" && ts.isIdentifier(node)) return true;
  if (!node.expression || (!ts.isPropertyAccessExpression(node) && !ts.isElementAccessExpression(node)))
    return false;
  return (name === "require" && memberName(node.expression) === "module")
    || (["resolve", "glob", "globEager"].includes(name) && isMeta(node.expression));
}

function directCall(node) {
  let expression = node;
  while (expression.parent && unwrap(expression.parent) === node) expression = expression.parent;
  const parent = expression.parent;
  return parent && ((ts.isCallExpression(parent) && parent.expression === expression)
    || (memberName(parent) === "resolve" && parent.expression === expression
      && ts.isCallExpression(parent.parent) && parent.parent.expression === parent));
}

export function boundaries(workspace, emit) {
  const aliases = checkAliases(workspace, emit);
  const testingRoot = workspace.names.get(testingPackage);
  const pointsToTesting = (target) => testingRoot && target
    && workspace.owner(withoutResourceSuffix(target)) === testingRoot;
  for (const [dir, manifest] of workspace.manifests) {
    const file = posix.join(dir, "package.json");
    checkManifest(file, workspace.owner(file), manifest, workspace,
      (rule, message) => emit(file, 1, "boundaries." + rule, message));
  }
  for (const [file, text] of workspace.files) {
    const from = workspace.owner(file);
    if (/\.(?:css|html)$/i.test(file)) {
      const styles = /\.css$/i.test(file) ? [{ css: text, offset: 0 }] : htmlStyles(text);
      for (const { css, offset } of styles) {
        checkCssImports(css, (pos, spec) => {
          const report = (rule, message) => emit(file, text.slice(0, offset + pos).split(/\r\n|\n|\r/).length,
            "boundaries." + rule, message);
          validSpecifier(spec, from, file, workspace, report);
          checkTestingSpecifier(withoutResourceSuffix(spec), from, file, workspace, report);
        });
      }
    }
  }
  for (const [file, tree] of scriptTrees(workspace.files, emit, { moduleSources: true })) {
    const from = workspace.owner(file);
    const borders = townBorders(file, from, tree, emit, (spec) => moduleTargets(spec, from, workspace));
    function inspect(node, value, glob = false) {
      const report = (rule, message) => emit(file, lineAt(tree, node.getStart(tree)), "boundaries." + rule, message);
      // For module paths stay consistent with ESLint's static literal convention.
      value = unwrap(value);
      if (!value || !ts.isStringLiteralLike(value)) {
        report("static", "Module specifiers must be static strings.");
        return;
      }
      const spec = glob ? value.text.replace(/^!/, "") : withoutResourceSuffix(value.text);
      // TypeScript and Node can match the literal alias while Vite strips a resource suffix.
      const spellings = spec === value.text ? [spec] : [spec, value.text];
      if (!glob) borders.specifier(node, value.text);
      const resolutions = !glob && !spec.startsWith(".")
        ? spellings.map((name) => resolveAliases(name, file, from, aliases, workspace)) : [];
      if (resolutions.some(({ escapes }) => escapes))
        report("alias", "Module alias resolves outside the importing package.");
      if (resolutions.some(({ targets }) => targets.some(pointsToTesting)))
        testingUse(file, from, report);
      if (spec.startsWith("#") && !glob) {
        const manifestDir = from ?? ".";
        const imports = workspace.manifests.get(manifestDir)?.imports;
        const targets = spellings.flatMap((name) => packageImportTargets(imports, name) ?? []);
        if (!targets.length && !resolutions.some(({ declared }) => declared))
          report("alias", "Unknown package import or TypeScript path alias.");
        for (const target of targets) {
          if (typeof target !== "string") continue;
          const clean = withoutResourceSuffix(target);
          checkTestingSpecifier(clean, from, file, workspace, report, true);
          if (clean.startsWith(".") && pointsToTesting(posix.join(manifestDir, clean))
              && testingRoot !== from) {
            validSpecifier(clean, from, posix.join(manifestDir, "package.json"), workspace, report);
            testingUse(file, from, report);
          }
        }
      } else {
        validSpecifier(spec, from, file, workspace, report, { glob });
        if (!glob) checkTestingSpecifier(spec, from, file, workspace, report);
      }
    }
    for (const reference of tree.referencedFiles) {
      const value = ts.factory.createStringLiteral(reference.fileName.startsWith(".") ? reference.fileName :
        "./" + reference.fileName);
      if (unsafePath(reference.fileName))
        emit(file, lineAt(tree, reference.pos), "boundaries.path", "Unsafe TypeScript path reference.");
      else inspect(tree, value);
    }
    for (const reference of tree.typeReferenceDirectives)
      inspect(tree, ts.factory.createStringLiteral(reference.fileName));

    walk(tree, (node) => {
      borders.visit(node);
      const line = () => lineAt(tree, node.getStart(tree));
      const html = ts.isIdentifier(node) ? node.text : folded(node);
      if (rawHtml.has(html))
        emit(file, line(), "boundaries.raw-html", "Raw HTML injection keys are forbidden.");
      if (from === townStage && (ts.isJsxElement(node) || ts.isJsxSelfClosingElement(node) || ts.isJsxFragment(node)))
        emit(file, line(), "boundaries.town-stage", "town-stage is vanilla Three.js and cannot render JSX.");
      if (memberName(node) === "createRequire" || (moduleLoader(node) && !directCall(node)
        && !(ts.isPropertyAccessExpression(node.parent) && node.parent.name === node)))
        emit(file, line(), "boundaries.static", "Module loaders must be called directly with a static specifier.");
      if (ts.isImportDeclaration(node) || (ts.isExportDeclaration(node) && node.moduleSpecifier))
        inspect(node, node.moduleSpecifier);
      if (ts.isImportTypeNode(node)) inspect(node, node.argument.literal);
      if (ts.isExternalModuleReference(node)) inspect(node, node.expression);
      if (ts.isNewExpression(node) && memberName(node.expression) === "URL") {
        const base = unwrap(node.arguments?.[1]);
        if (memberName(base) === "url" && isMeta(base.expression))
          inspect(node, node.arguments[0]);
      }
      if (!ts.isCallExpression(node)) return;

      const callee = unwrap(node.expression);
      const name = memberName(callee);
      if (ts.isElementAccessExpression(callee) && name === undefined
        && ["module", "require"].includes(memberName(callee.expression))) {
        emit(file, line(), "boundaries.static", "Computed module loaders must have a static name.");
      }
      if (callee.kind === ts.SyntaxKind.ImportKeyword || name === "require"
          || (name === "resolve" && callee.expression && ts.isIdentifier(callee.expression) && callee.expression.text === "require"))
        inspect(node, node.arguments[0]);
      if (!(ts.isPropertyAccessExpression(callee) || ts.isElementAccessExpression(callee))
          || !isMeta(callee.expression)) return;
      if (name === "resolve") inspect(node, node.arguments[0]);
      if (name === undefined) emit(file, line(), "boundaries.static", "Computed module loaders must have a static name.");
      if (name === "glob" || name === "globEager") {
        const arg = unwrap(node.arguments[0]);
        const patterns = arg && ts.isArrayLiteralExpression(arg) ? arg.elements : [arg];
        for (const pattern of patterns) inspect(node, pattern, true);
        // A base option changes the origin of *all* patterns, including ../
        // traversals. Require the default origin so each check above is sound.
        const options = unwrap(node.arguments[1]);
        if (options && (!ts.isObjectLiteralExpression(options) || options.properties.some((item) =>
          !item.name || ts.isComputedPropertyName(item.name) || item.name.text === "base"))) {
          emit(file, line(), "boundaries.relative", "Use static glob options and the importing file as the base.");
        }
      }
    });
    borders.done();
  }
}
