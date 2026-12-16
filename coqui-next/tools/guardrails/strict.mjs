import ts from "typescript";
import { readConfigs } from "./tsconfig.mjs";
import { lineAt, script, source, walk } from "./workspace.mjs";

function* comments(tree) {
  const seen = new Set();
  function* visit(node) {
    for (const range of [
      ...ts.getLeadingCommentRanges(tree.text, node.pos) ?? [],
      ...ts.getTrailingCommentRanges(tree.text, node.end) ?? [],
    ]) {
      if (seen.has(range.pos)) continue;
      seen.add(range.pos);
      yield range;
    }
    for (const child of node.getChildren(tree)) yield* visit(child);
  }
  yield* visit(tree);
}

export function strict(workspace, emit) {
  readConfigs(workspace, emit, true);
  for (const [file, text] of workspace.files) {
    if (!script.test(file)) continue;
    const tree = source(file, text, emit);
    const report = (offset, rule, message) => emit(file, lineAt(tree, offset), "strict." + rule, message);
    walk(tree, (node) => {
      if (node.kind === ts.SyntaxKind.AnyKeyword)
        report(node.getStart(tree), "any", "Explicit any is forbidden. Use unknown and narrow it.");
      if (ts.isNonNullExpression(node))
        report(node.getStart(tree), "assertion", "Non-null assertions bypass type checking.");
    });
    for (const { pos, end } of comments(tree)) {
      // TS also recognises triple-slash directives, including /// @ts-ignore.
      const comment = text.slice(pos + 2, end).replace(/^\/(?!\/)/, " ").replace(/\*\/$/, "");
      for (const match of comment.matchAll(/^\s*\*?\s*@(ts-ignore|ts-nocheck|ts-expect-error)\b([^\r\n]*)/gm)) {
        const [, directive, reason] = match;
        if (directive !== "ts-expect-error" || reason.trim().length < 10)
          report(pos + match.index, "ts-comment", "Use a checked @ts-expect-error with a description of at least 10 characters.");
      }
      if (/^\s*\*?\s*(?:eslint(?:-|\s|$)|global(?:s)?\s|exported\s)/m.test(comment))
        report(pos, "lint-comment", "Inline ESLint configuration is disabled in this workspace.");
    }
  }
}
