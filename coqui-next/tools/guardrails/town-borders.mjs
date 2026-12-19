import ts from "typescript";
import { lineAt, memberName, production, propertyName, unwrap, within } from "./workspace.mjs";

// Town Borders (Salim, 2026-12-19): @coqui/town-stage alone owns 3D space.
// Feature and core packages name places by symbolic anchor and spot IDs.
const scoped = (from) => /^packages\/(?:features|core)\//.test(from ?? "");
const spatialPackages = new Set(["@coqui/town-stage", "@coqui/town-scenes"]);
export const spatialHelpers = new Set([
  "Vec3", "WorldBox3", "worldPointToLayout", "layoutPointToWorld", "box3", "box3FromCenter", "vec3",
  "StageVec3", "StageWorldBox3", "StageFloorSpaceMapping",
]);
export const threeModule = (spec) => /^(?:@types\/)?three(?:\/|$)/.test(spec);

// Shrinking ratchet: the legacy files on main when the rule landed, with their
// exact allowances. Never add a file or raise a number. A smaller count or a
// deleted file passes, so the Town slice that removes these files needs no
// guardrails change; lower or delete the entry here once it has merged.
export const spatialRatchet = Object.freeze({
  "packages/features/town/src/avatar-preview-parts.ts": { three: 1 },
  "packages/features/town/src/avatar-preview-scene.ts": { three: 1 },
  "packages/features/town/src/family-house-spatial.ts": {
    helpers: ["layoutPointToWorld", "Vec3"], coordinates: 4,
  },
  "packages/features/town/src/family-house-targets.ts": { helpers: ["worldPointToLayout"] },
  "packages/features/town/src/stage-snapshot.ts": { helpers: ["worldPointToLayout"] },
  "packages/features/town/src/stage-view.tsx": { helpers: ["worldPointToLayout"] },
  "packages/features/town/src/target-approach.ts": { helpers: ["worldPointToLayout"] },
});

const testName = /\.(?:test|spec)\.[cm]?[jt]sx?$/i;
const localPath = (file, from) => file.slice(from.length + 1);
// Three.js is allowed in tests and dev tools; spatial rules cover shipped src/** only.
const threeScope = (file, from) => scoped(from) && production(file, from) && !testName.test(file);
const spatialScope = (file, from) => scoped(from) && within(localPath(file, from), "src") && !testName.test(file);

const packageName = (spec) => spec.split(/[?#]/, 1)[0].split("/").slice(0, spec.startsWith("@") ? 2 : 1).join("/");

function numeric(node) {
  node = unwrap(node);
  if (node && ts.isPrefixUnaryExpression(node) && [ts.SyntaxKind.MinusToken, ts.SyntaxKind.PlusToken]
    .includes(node.operator)) node = unwrap(node.operand);
  return Boolean(node && ts.isNumericLiteral(node));
}

function coordinateLiteral(node) {
  if (ts.isObjectLiteralExpression(node)) {
    const axes = new Map();
    for (const item of node.properties) {
      if (ts.isPropertyAssignment(item)) axes.set(propertyName(item.name), item.initializer);
    }
    return ["x", "y", "z"].every((axis) => axes.has(axis) && numeric(axes.get(axis)));
  }
  if (ts.isCallExpression(node))
    return memberName(unwrap(node.expression)) === "vec3" && node.arguments.some(numeric);
  return ts.isNewExpression(node) && memberName(unwrap(node.expression)) === "Vector3";
}

function spatialModule(node) {
  node = unwrap(node);
  return Boolean(node && ts.isStringLiteralLike(node) && spatialPackages.has(packageName(node.text)));
}

function loadedModule(node) {
  node = unwrap(node);
  if (node && ts.isAwaitExpression(node)) node = unwrap(node.expression);
  if (!node || !ts.isCallExpression(node)) return false;
  const callee = unwrap(node.expression);
  return (callee.kind === ts.SyntaxKind.ImportKeyword || memberName(callee) === "require")
    && spatialModule(node.arguments[0]);
}

const ratchetMessage = (what, count, allowed) => allowed
  ? `${what} (${count} found). The Town Borders ratchet allows only ${allowed} here and must shrink.`
  : `${what}.`;

// Inspects one script tree. Call visit(node) for each walked node, then done().
export function townBorders(file, from, tree, emit) {
  const three = threeScope(file, from);
  const spatial = spatialScope(file, from);
  const allowance = spatialRatchet[file] ?? {};
  const imports = [];
  const literals = [];
  const helpers = [];
  const namespaces = new Set();
  const helper = (node, name) => {
    if (spatialHelpers.has(name) || name === "*") helpers.push([node, name]);
  };
  return {
    // Called for every static module specifier that boundaries inspects.
    specifier(node, spec) {
      if (three && threeModule(spec)) imports.push(node);
    },
    visit(node) {
      if (!spatial) return;
      if (coordinateLiteral(node)) literals.push(node);
      if ((ts.isImportDeclaration(node) || ts.isExportDeclaration(node)) && spatialModule(node.moduleSpecifier)) {
        const bindings = ts.isImportDeclaration(node) ? node.importClause?.namedBindings : node.exportClause;
        if (!bindings) {
          if (ts.isExportDeclaration(node)) helper(node, "*");
        } else if (ts.isNamespaceImport(bindings) || ts.isNamespaceExport(bindings)) {
          if (ts.isExportDeclaration(node)) helper(node, "*");
          else namespaces.add(bindings.name.text);
        } else {
          for (const element of bindings.elements) helper(element, (element.propertyName ?? element.name).text);
        }
      }
      if (ts.isImportEqualsDeclaration(node) && ts.isExternalModuleReference(node.moduleReference)
          && spatialModule(node.moduleReference.expression)) namespaces.add(node.name.text);
      if (ts.isImportTypeNode(node) && spatialModule(node.argument.literal) && node.qualifier)
        helper(node, ts.isIdentifier(node.qualifier) ? node.qualifier.text : node.qualifier.left.getText(tree));
      if (ts.isVariableDeclaration(node) && loadedModule(node.initializer)) {
        if (ts.isObjectBindingPattern(node.name)) {
          for (const element of node.name.elements)
            helper(element, propertyName(element.propertyName ?? element.name));
        } else if (ts.isIdentifier(node.name)) namespaces.add(node.name.text);
      }
      if ((ts.isPropertyAccessExpression(node) && ts.isIdentifier(node.expression)
          && namespaces.has(node.expression.text)) || (ts.isQualifiedName(node) && ts.isIdentifier(node.left)
          && namespaces.has(node.left.text))) {
        helper(node, ts.isQualifiedName(node) ? node.right.text : node.name.text);
      }
      if (ts.isPropertyAccessExpression(node) && loadedModule(node.expression)) helper(node, node.name.text);
    },
    done() {
      const report = (node, rule, message) => emit(file, lineAt(tree, node.getStart(tree)), "boundaries." + rule, message);
      const allowedThree = allowance.three ?? 0;
      if (imports.length > allowedThree) {
        for (const node of imports.slice(allowedThree)) report(node, "three", ratchetMessage(
          "Only packages/rendering/** may import three; features and core use @coqui/town-stage",
          imports.length, allowedThree));
      }
      const allowedLiterals = allowance.coordinates ?? 0;
      if (literals.length > allowedLiterals) {
        for (const node of literals.slice(allowedLiterals)) report(node, "coordinates", ratchetMessage(
          "Features and core cannot hardcode 3D world coordinates; name a stage anchor or spot ID",
          literals.length, allowedLiterals));
      }
      const allowedHelpers = new Set(allowance.helpers ?? []);
      for (const [node, name] of helpers) {
        if (allowedHelpers.has(name)) continue;
        report(node, "spatial", `Features and core cannot use the metric spatial helper ${
          name === "*" ? "re-export" : name} from @coqui/town-stage or @coqui/town-scenes; use symbolic stage IDs.`);
      }
    },
  };
}

// Manifest rule: three may appear only in devDependencies of features and core (for tests).
export function townBorderManifest(from, group, name, alias, report) {
  if (scoped(from) && group !== "devDependencies" && (threeModule(name) || (alias && threeModule(alias))))
    report("three", `Only packages/rendering/** may depend on three; declare it in devDependencies for tests.`);
}
