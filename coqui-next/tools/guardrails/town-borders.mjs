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

const ratchetMessage = (what, count, allowed) => allowed
  ? `${what} (${count} found). The Town Borders ratchet allows only ${allowed} here and must shrink.`
  : `${what}.`;

const exported = (node) => Boolean(ts.getCombinedModifierFlags(node) & ts.ModifierFlags.Export);

const isScopeNode = (node) => ts.isSourceFile(node) || ts.isBlock(node) || ts.isModuleBlock(node)
  || ts.isCaseBlock(node) || ts.isFunctionLike(node) || ts.isCatchClause(node)
  || ts.isForStatement(node) || ts.isForInStatement(node) || ts.isForOfStatement(node);

function scopeOf(node, fallback) {
  for (let current = node?.parent; current; current = current.parent) {
    if (isScopeNode(current)) return current;
  }
  return fallback;
}

function collectBoundNames(name, out) {
  if (!name) return;
  if (ts.isIdentifier(name)) out.add(name.text);
  else if (ts.isObjectBindingPattern(name) || ts.isArrayBindingPattern(name)) {
    for (const element of name.elements) {
      if (ts.isBindingElement(element)) collectBoundNames(element.name, out);
    }
  }
}

// Inspects one script tree. Call visit(node) for each walked node, then done().
// resolve(spec) lists every package a specifier can load: itself, its package
// #imports targets and the npm:/workspace: dependency aliases declared for it.
export function townBorders(file, from, tree, emit, resolve = (spec) => [spec]) {
  const three = threeScope(file, from);
  const spatial = spatialScope(file, from);
  const allowance = spatialRatchet[file] ?? {};
  const imports = [];
  const literals = [];
  const helpers = [];
  // Lexically scoped bindings that hold a whole spatial module, and local names of imported helpers.
  const scopedNamespaces = new Map();
  const scopeDecls = new Map();
  const locals = new Map();
  const localExports = [];
  const declaredInScope = (scope) => {
    let names = scopeDecls.get(scope);
    if (names) return names;
    names = new Set();
    if (ts.isFunctionLike(scope)) {
      for (const param of scope.parameters) collectBoundNames(param.name, names);
      if (scope.name && ts.isIdentifier(scope.name)) names.add(scope.name.text);
    } else if (ts.isCatchClause(scope) && scope.variableDeclaration) {
      collectBoundNames(scope.variableDeclaration.name, names);
    } else if ((ts.isForStatement(scope) || ts.isForInStatement(scope) || ts.isForOfStatement(scope))
        && scope.initializer && ts.isVariableDeclarationList(scope.initializer)) {
      for (const decl of scope.initializer.declarations) collectBoundNames(decl.name, names);
    } else if (ts.isBlock(scope) || ts.isSourceFile(scope) || ts.isModuleBlock(scope)) {
      for (const statement of scope.statements) {
        if (ts.isVariableStatement(statement)) {
          for (const decl of statement.declarationList.declarations) collectBoundNames(decl.name, names);
        } else if ((ts.isFunctionDeclaration(statement) || ts.isClassDeclaration(statement)) && statement.name) {
          names.add(statement.name.text);
        }
      }
    }
    scopeDecls.set(scope, names);
    return names;
  };
  const helper = (node, name, reexport = false, namedImport = false) => {
    if (name === undefined || name === "*" || spatialHelpers.has(name))
      helpers.push([node, name ?? "*", reexport, namedImport]);
  };
  const spatialModule = (node) => {
    node = unwrap(node);
    return Boolean(node && ts.isStringLiteralLike(node)
      && resolve(node.text).some((spec) => spatialPackages.has(packageName(spec))));
  };
  const loadedModule = (node) => {
    node = unwrap(node);
    if (node && ts.isAwaitExpression(node)) node = unwrap(node.expression);
    if (!node || !ts.isCallExpression(node)) return false;
    const callee = unwrap(node.expression);
    return (callee.kind === ts.SyntaxKind.ImportKeyword || memberName(callee) === "require")
      && spatialModule(node.arguments[0]);
  };
  const isNamespace = (node) => {
    if (!ts.isIdentifier(node)) return false;
    for (let current = node.parent; current; current = current.parent) {
      if (!isScopeNode(current)) continue;
      if (scopedNamespaces.get(current)?.has(node.text)) return true;
      if (declaredInScope(current).has(node.text)) return false;
    }
    return false;
  };
  // An expression whose value is a whole spatial module (or a promise/spread copy of one).
  const moduleValue = (node) => {
    node = unwrap(node);
    if (node && ts.isAwaitExpression(node)) node = unwrap(node.expression);
    if (!node) return false;
    if (ts.isObjectLiteralExpression(node))
      return node.properties.some((item) => ts.isSpreadAssignment(item) && moduleValue(item.expression));
    return isNamespace(node) || loadedModule(node);
  };
  const addNamespace = (name, scope) => {
    const target = scope ?? tree;
    let names = scopedNamespaces.get(target);
    if (!names) scopedNamespaces.set(target, names = new Set());
    names.add(name);
  };
  // A binding that receives a whole spatial module.
  const bind = (name, { isExported = false, scope = null } = {}) => {
    if (ts.isIdentifier(name)) {
      if (isExported) helper(name, "*", true);
      addNamespace(name.text, scope ?? scopeOf(name, tree));
    } else if (ts.isObjectBindingPattern(name)) {
      for (const element of name.elements) {
        if (element.dotDotDotToken) bind(element.name, { isExported, scope });
        else {
          const key = element.propertyName ? propertyName(element.propertyName)
            : ts.isIdentifier(element.name) ? element.name.text : undefined;
          helper(element, key, isExported);
          if (spatialHelpers.has(key) && ts.isIdentifier(element.name)) locals.set(element.name.text, key);
        }
      }
    }
  };
  const bindAssignment = (obj) => {
    for (const item of obj.properties) {
      if (ts.isSpreadAssignment(item)) {
        const target = unwrap(item.expression);
        if (target && ts.isIdentifier(target)) addNamespace(target.text, scopeOf(target, tree));
      } else if (ts.isShorthandPropertyAssignment(item)) {
        const key = item.name.text;
        helper(item, key);
        if (spatialHelpers.has(key)) locals.set(key, key);
      } else if (ts.isPropertyAssignment(item)) {
        const key = propertyName(item.name);
        helper(item, key);
        const target = unwrap(item.initializer);
        if (spatialHelpers.has(key) && target && ts.isIdentifier(target)) locals.set(target.text, key);
      }
    }
  };
  // Imports are hoisted, so a use can precede them: learn their bindings first.
  if (spatial) {
    for (const statement of tree.statements) {
      if (ts.isImportDeclaration(statement) && spatialModule(statement.moduleSpecifier)) {
        const bindings = statement.importClause?.namedBindings;
        if (bindings && ts.isNamespaceImport(bindings)) addNamespace(bindings.name.text, tree);
        else if (bindings) {
          for (const element of bindings.elements) {
            const name = (element.propertyName ?? element.name).text;
            if (spatialHelpers.has(name)) locals.set(element.name.text, name);
          }
        }
      }
      if (ts.isImportEqualsDeclaration(statement) && ts.isExternalModuleReference(statement.moduleReference)
          && spatialModule(statement.moduleReference.expression)) addNamespace(statement.name.text, tree);
    }
  }
  return {
    // Called for every static module specifier that boundaries inspects.
    specifier(node, spec) {
      if (three && resolve(spec).some(threeModule)) imports.push(node);
    },
    visit(node) {
      if (!spatial) return;
      if (coordinateLiteral(node)) literals.push(node);
      if (ts.isImportDeclaration(node) && spatialModule(node.moduleSpecifier)) {
        const bindings = node.importClause?.namedBindings;
        if (bindings && ts.isNamedImports(bindings))
          for (const element of bindings.elements) helper(element, (element.propertyName ?? element.name).text, false, true);
      }
      // A re-export hands the helper to files outside the ratchet: never allowed.
      if (ts.isExportDeclaration(node) && node.moduleSpecifier && spatialModule(node.moduleSpecifier)) {
        const bindings = node.exportClause;
        if (!bindings || ts.isNamespaceExport(bindings)) helper(node, "*", true);
        else for (const element of bindings.elements) helper(element, (element.propertyName ?? element.name).text, true);
      }
      if (ts.isExportDeclaration(node) && !node.moduleSpecifier && node.exportClause
          && ts.isNamedExports(node.exportClause)) {
        for (const element of node.exportClause.elements) localExports.push([element, (element.propertyName ?? element.name).text]);
      }
      if (ts.isExportAssignment(node)) {
        const value = unwrap(node.expression);
        if (moduleValue(value)) helper(node, "*", true);
        else if (value && ts.isIdentifier(value)) localExports.push([node, value.text]);
      }
      if (ts.isImportTypeNode(node) && spatialModule(node.argument.literal) && node.qualifier)
        helper(node, ts.isIdentifier(node.qualifier) ? node.qualifier.text : node.qualifier.left.getText(tree));
      if (ts.isVariableDeclaration(node) && node.initializer) {
        const value = unwrap(node.initializer);
        const isExported = exported(node)
          || Boolean(node.parent?.parent && ts.isVariableStatement(node.parent.parent) && exported(node.parent.parent));
        if (moduleValue(value)) {
          bind(node.name, { isExported, scope: scopeOf(node, tree) });
        } else if (ts.isIdentifier(value) && locals.has(value.text)) {
          if (isExported) helper(node, locals.get(value.text), true);
          if (ts.isIdentifier(node.name)) locals.set(node.name.text, locals.get(value.text));
        }
      }
      if (ts.isBinaryExpression(node) && node.operatorToken.kind === ts.SyntaxKind.EqualsToken && moduleValue(node.right)) {
        const left = unwrap(node.left);
        if (left && ts.isObjectLiteralExpression(left)) bindAssignment(left);
        else if (left && ts.isIdentifier(left)) addNamespace(left.text, scopeOf(left, tree));
      }
      // import("…").then(({ helper }) => …) and pending.then((stage) => …)
      if (ts.isCallExpression(node) && memberName(unwrap(node.expression)) === "then"
          && ts.isPropertyAccessExpression(unwrap(node.expression)) && moduleValue(unwrap(node.expression).expression)) {
        const callback = unwrap(node.arguments[0]);
        if (callback && (ts.isArrowFunction(callback) || ts.isFunctionExpression(callback)) && callback.parameters[0])
          bind(callback.parameters[0].name, { scope: callback });
      }
      if ((ts.isPropertyAccessExpression(node) || ts.isElementAccessExpression(node)) && moduleValue(node.expression))
        helper(node, memberName(node));
      if (ts.isQualifiedName(node) && isNamespace(node.left))
        helper(node, node.right.text);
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
      for (const [node, name] of localExports) {
        if (locals.has(name)) helper(node, locals.get(name), true);
        else if (scopedNamespaces.get(tree)?.has(name)) helper(node, "*", true);
      }
      // Each listed helper may appear once, strictly as the named import binding it had on main.
      const budget = new Set(allowance.helpers ?? []);
      const seen = new Map();
      for (const [node, name, reexport, namedImport] of helpers) {
        if (namedImport && !reexport) {
          const count = (seen.get(name) ?? 0) + 1;
          seen.set(name, count);
          if (budget.has(name) && count === 1) continue;
        }
        const what = name === "*" ? "a whole spatial module" : `the metric spatial helper ${name}`;
        report(node, "spatial", reexport
          ? `Features and core cannot re-export ${what} from @coqui/town-stage or @coqui/town-scenes.`
          : `Features and core cannot use ${what} from @coqui/town-stage or @coqui/town-scenes; use symbolic stage IDs${
            budget.has(name) ? ". The Town Borders ratchet allows one named import here and must shrink" : ""}.`);
      }
    },
  };
}

// Manifest rule: three may appear only in devDependencies of features and core (for tests).
export function townBorderManifest(from, group, name, alias, report) {
  if (scoped(from) && group !== "devDependencies" && (threeModule(name) || (alias && threeModule(alias))))
    report("three", `Only packages/rendering/** may depend on three; declare it in devDependencies for tests.`);
}
