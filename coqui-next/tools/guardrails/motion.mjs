import ts from "typescript";
import { guarded } from "./guards.mjs";
import { cssDeclarations, htmlStyles } from "./markup.mjs";
import { folded, lineAt, memberName, production, propertyName, scriptTrees, unwrap, walk } from "./workspace.mjs";

const preference = /\(\s*prefers-reduced-motion\s*:\s*(reduce|no-preference)\s*\)/i;
const motionProperty = /^(?:-webkit-)?(?:(animation|transition)(?:-|$)|(scroll)-behavior$)/i;
const scriptCalls = /^(?:animate|requestAnimationFrame|startViewTransition|setAnimationLoop|animateTo)$/;
const scrollCalls = /^(?:scroll|scrollTo|scrollBy|scrollIntoView)$/;
const normalize = (value) => value.replace(/\s+/g, " ").trim();
const selector = (declaration) => normalize(declaration.scopes.filter((scope) => !scope.startsWith("@")).join(" "));
const scope = (declaration) => declaration.scopes.filter((scope) => scope.startsWith("@")
  && !/^@media\s*\(\s*prefers-reduced-motion\s*:\s*(?:reduce|no-preference)\s*\)\s*$/i.test(scope)).map(normalize).join("\n");
const propertyGroup = (property) => motionProperty.exec(property)?.slice(1).find(Boolean)?.toLowerCase();

function disabled(property, value) {
  property = property.replace(/^-webkit-/, "");
  const clean = value.trim().toLowerCase().replace(/\s*!\s*important$/, "");
  if (property === "scroll-behavior") return /^(?:auto|initial|unset)$/.test(clean);
  // A reset can also mean running (play-state) or all (transition-property).
  if (/^(?:initial|unset)$/.test(clean))
    return /^(?:animation|transition|animation-name|(?:animation|transition)-duration)$/.test(property);
  if (property === "animation-play-state") return clean.split(",").every((part) => part.trim() === "paused");
  if (property === "animation-name" || property === "transition-property") return clean === "none";
  const shorthand = property === "animation" || property === "transition";
  if (!shorthand && !/^(?:animation|transition)-(?:duration|delay)$/.test(property)) return false;
  // A zero duration on one track says nothing about the other tracks. Mask
  // easing functions so commas in steps() and cubic-bezier() stay internal.
  const tracks = clean.replace(/\b(?:cubic-bezier|steps|linear)\([^()]*\)/g, "ease");
  return tracks.split(",").every((item) => {
    if (item.trim() === "none") return shorthand;
    if (item.includes("(")) return false; // Unresolved duration, including var() and calc().
    const times = [...item.matchAll(/(?:^|\s)([+-]?(?:\d*\.)?\d+)m?s\b/g)];
    return times.length > 0 && times.every(([, time]) => Number(time) === 0);
  });
}

function motionMedia(scopes, choice) {
  return scopes.some((scope) => /^@media\b/i.test(scope) && scope.split(",").every((query) =>
    !/\b(?:not|or)\b/i.test(query) && preference.exec(query)?.[1].toLowerCase() === choice));
}

function cssMotion(text, report) {
  const rules = [...cssDeclarations(text)].filter(({ property }) => propertyGroup(property));
  const overrides = rules.filter((rule) => motionMedia(rule.scopes, "reduce") && disabled(rule.property, rule.value));
  for (const rule of rules) {
    const group = propertyGroup(rule.property);
    if (disabled(rule.property, rule.value) || motionMedia(rule.scopes, "no-preference")) continue;
    const covered = overrides.some((override) => {
      if (propertyGroup(override.property) !== group || scope(rule) !== scope(override)) return false;
      if (override.property !== group && override.property !== rule.property
        && !/(?:-duration|-play-state|-name|-property)$/.test(override.property)) return false;
      const important = /!\s*important\s*$/i.test(override.value);
      const originalImportant = /!\s*important\s*$/i.test(rule.value);
      if (originalImportant && !important) return false;
      const target = selector(override);
      if (target === selector(rule))
        return (important && !originalImportant) || override.offset > rule.offset;
      // * cannot beat a more specific important rule and doesn't target pseudo-elements.
      return important && !originalImportant && !selector(rule).includes("::")
        && target.split(",").some((item) => item.trim() === "*");
    });
    if (!covered) report(rule.offset, "Provide a reduced-motion override for this CSS animation, transition or smooth scroll.");
  }
}

function mediaFact(expression) {
  expression = unwrap(expression);
  if (memberName(expression) !== "matches") return undefined;
  const call = unwrap(expression.expression);
  if (!call || !ts.isCallExpression(call) || memberName(call.expression) !== "matchMedia") return undefined;
  const query = folded(call.arguments[0])?.trim();
  if (/^\(\s*prefers-reduced-motion\s*:\s*reduce\s*\)$/i.test(query ?? "")) return false;
  if (/^\(\s*prefers-reduced-motion\s*:\s*no-preference\s*\)$/i.test(query ?? "")) return true;
  return undefined;
}

function jsxMotion(node) {
  if (!ts.isJsxAttribute(node) || !/^(?:animate|whileHover|whileTap|whileInView|exit|layout|layoutId)$/.test(
    propertyName(node.name) ?? "")) return false;
  return /^(?:motion|m)\./.test(node.parent.parent.tagName?.getText() ?? "");
}

export function motion(workspace, emit) {
  const files = [...workspace.files].filter(([file]) => production(file, workspace.owner(file)));
  for (const [file, text] of files) {
    const report = (line, message) => emit(file, line, "motion.reduced", message);
    if (/\.css$/i.test(file)) {
      cssMotion(text, (offset, message) => report(text.slice(0, offset).split(/\r\n|\n|\r/).length, message));
      continue;
    }
    if (/\.html$/i.test(file)) {
      for (const { css, offset } of htmlStyles(text))
        cssMotion(css, (pos, message) => report(text.slice(0, offset + pos).split(/\r\n|\n|\r/).length, message));
    }
  }
  for (const [file, tree] of scriptTrees(files, emit)) {
    const report = (line, message) => emit(file, line, "motion.reduced", message);
    const motionBindings = new Map();
    const declarations = new Map();
    const hooks = new Set();
    for (const statement of tree.statements) {
      const spec = ts.isImportDeclaration(statement) ? folded(statement.moduleSpecifier) : undefined;
      if (spec !== "@coqui/ui" && spec !== "motion/react" && spec !== "framer-motion") continue;
      for (const element of statement.importClause?.namedBindings?.elements ?? [])
        if ((element.propertyName ?? element.name).text === "useReducedMotion") hooks.add(element.name.text);
    }
    walk(tree, (node) => {
      if (ts.isVariableDeclaration(node) || ts.isParameter(node)) {
        if (!ts.isIdentifier(node.name)) return;
        const name = node.name.text;
        declarations.set(name, (declarations.get(name) ?? 0) + 1);
        const init = unwrap(node.initializer);
        if (!init || !(node.parent.flags & ts.NodeFlags.Const)) return;
        const safe = mediaFact(init);
        if (safe !== undefined) motionBindings.set(name, safe);
        if (ts.isCallExpression(init) && ts.isIdentifier(init.expression) && hooks.has(init.expression.text))
          motionBindings.set(name, false);
      }
    });
    const fact = (node, truth) => mediaFact(node) === truth
      || (ts.isIdentifier(node) && declarations.get(node.text) === 1 && motionBindings.get(node.text) === truth);
    walk(tree, (node) => {
      const line = (offset = 0) => lineAt(tree, node.getStart(tree) + offset);
      if (ts.isTaggedTemplateExpression(node) && /^(?:css|keyframes)$/.test(memberName(node.tag) ?? "")) {
        const css = folded(node.template) ?? node.template.getText().slice(1, -1).replace(/\$\{[^}]*\}/g, "dynamic");
        cssMotion(css, (offset, message) => report(line(offset), message));
      }
      if (ts.isJsxAttribute(node) && propertyName(node.name) === "style") {
        const css = folded(node.initializer);
        if (css) cssMotion(css, (offset, message) => report(line(offset), message));
      }
      if (ts.isJsxElement(node) && node.openingElement.tagName.getText() === "style") {
        for (const child of node.children) {
          const css = ts.isJsxText(child) ? child.text : ts.isJsxExpression(child) ? folded(child.expression) : undefined;
          if (css) cssMotion(css, (offset, message) => report(line(offset), message));
        }
      }
      let active = jsxMotion(node);
      if (ts.isCallExpression(node)) {
        const callee = memberName(unwrap(node.expression)) ?? "";
        active = scriptCalls.test(callee);
      }
      if (ts.isPropertyAssignment(node) || ts.isBinaryExpression(node)) {
        const assignment = ts.isBinaryExpression(node) && node.operatorToken.kind === ts.SyntaxKind.EqualsToken;
        const name = assignment ? memberName(node.left) : propertyName(node.name);
        const value = assignment ? node.right : node.initializer;
        if (name && value) {
          if (name === "behavior" && ts.isPropertyAssignment(node)) {
            const call = node.parent.parent;
            active = ts.isCallExpression(call) && scrollCalls.test(memberName(call.expression) ?? "")
              && folded(value) !== "auto" && folded(value) !== "instant";
          }
          const property = name.replace(/[A-Z]/g, (letter) => "-" + letter.toLowerCase());
          if (propertyGroup(property)) {
            const still = (expression) => disabled(property, folded(expression) ?? expression.getText(tree));
            if (ts.isConditionalExpression(value)) {
              active = !((still(value.whenTrue) && guarded(value.whenFalse, fact)) ||
                (still(value.whenFalse) && guarded(value.whenTrue, fact)) ||
                (still(value.whenTrue) && still(value.whenFalse)));
            } else {
              active = !still(value);
            }
          }
        }
      }
      if (active && !guarded(node, fact)) report(line(), "Guard scripted motion with the system reduced-motion preference.");
    });
  }
}
