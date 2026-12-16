import ts from "typescript";
import { guarded } from "./guards.mjs";
import { htmlTokens } from "./markup.mjs";
import { folded, lineAt, memberName, outputRoot, production, script, source, walk } from "./workspace.mjs";

const clientName = /\bVITE_[A-Z0-9_]+\b/gi;
const secretName = /SECRET|PASSWORD|PASSWD|CREDENTIAL|PRIVATE|SIGNING|(?:^|_)(?:TOKEN|KEY|BEARER|AUTH|DSN)(?:_|$)|APIKEY|ACCESSTOKEN|ACCESSKEY/i;
const publicNames = new Set(["VITE_SUPABASE_ANON_KEY", "VITE_SUPABASE_PUBLISHABLE_KEY", "VITE_STRIPE_PUBLISHABLE_KEY"]);
const qaHook = /(?:^|[^\w-])(?:__(?:COQUI_)?(?:QA|E2E)(?:_[\w]+)?|(?:coqui-)?(?:qa|e2e)-hook(?:s)?|(?:install|enable|register|mount)(?:Qa|QA|E2E)Hooks?|qaHooks?)(?=$|[^\w-])/i;
const envFile = /(?:^|\/)\.env(?:\.[^/]+)?$|(?:^|\/)[\w.-]+\.env$/;

function devFact(node, truth) {
  if (!truth || memberName(node) !== "DEV" || memberName(node.expression) !== "env") return false;
  const meta = node.expression.expression;
  return ts.isMetaProperty(meta) && meta.keywordToken === ts.SyntaxKind.ImportKeyword && meta.name.text === "meta";
}

function secret(value) {
  return [...value.matchAll(clientName)].some(([name]) =>
    !publicNames.has(name.toUpperCase()) && secretName.test(name.slice(5)));
}

export function release(workspace, emit) {
  for (const [file, text] of workspace.files) {
    const bundle = Boolean(outputRoot(file));
    const prod = production(file, workspace.owner(file));
    const shipsQa = bundle || (prod && !/^(?:tools|e2e)\//.test(file));
    const report = (line, rule, message) => emit(file, line, "release." + rule, message);
    const checkSecret = (value, line) => {
      if (secret(value)) report(line, "secret", "A secret-like value cannot use a VITE_ client variable.");
    };
    const checkQa = (line) => report(line, "qa-hook", "QA hooks must stay in test code or an import.meta.env.DEV branch.");
    const textLine = (offset) => text.slice(0, offset).split(/\r\n|\n|\r/).length;
    if (envFile.test(file)) {
      for (const match of text.matchAll(/^\s*(?:export\s+)?([\w]+)\s*=/gm)) checkSecret(match[1], textLine(match.index));
    } else if (script.test(file)) {
      const tree = source(file, text, emit);
      walk(tree, (node) => {
        const value = ts.isIdentifier(node) ? node.text : folded(node);
        if (value === undefined) return;
        const line = lineAt(tree, node.getStart(tree));
        // Vite config can expose values via define even though it is not bundled.
        if (bundle || prod || /(?:^|\/)vite\.config\.[cm]?[jt]s$/i.test(file)) checkSecret(value, line);
        if (!shipsQa || !qaHook.test(value)) return;
        if (bundle || !guarded(node, devFact)) checkQa(line);
      });
    } else if (/\.html$/i.test(file)) {
      for (const token of htmlTokens(text)) {
        const line = textLine(token.offset);
        for (const [name, value] of token.attributes) {
          checkSecret(value, line);
          if (shipsQa && (qaHook.test(name.replace(/^data-/, "")) || qaHook.test(value))) checkQa(line);
        }
      }
      // Inline scripts and Vite interpolation also ship in HTML. Strip comments only.
      const uncommented = text.replace(/<!--[\s\S]*?(?:-->|$)/g, (match) => match.replace(/[^\r\n]/g, " "));
      for (const match of uncommented.matchAll(/<script\b[^>]*>([\s\S]*?)<\/script\s*>/gi)) {
        const line = textLine(match.index);
        checkSecret(match[1], line);
        if (shipsQa && qaHook.test(match[1])) checkQa(line);
      }
      for (const match of uncommented.matchAll(/%VITE_[\w]+%/gi)) checkSecret(match[0], textLine(match.index));
    }
  }
}
