import ts from "typescript";
import { unwrap } from "./workspace.mjs";

const token = ts.SyntaxKind;

// True when a particular evaluation of the condition guarantees the safe state.
function implies(node, truth, fact) {
  node = unwrap(node);
  if (fact(node, truth)) return true;
  if (ts.isPrefixUnaryExpression(node) && node.operator === token.ExclamationToken)
    return implies(node.operand, !truth, fact);
  if (ts.isBinaryExpression(node)) {
    const operator = node.operatorToken.kind;
    if ((operator === token.AmpersandAmpersandToken && truth) || (operator === token.BarBarToken && !truth))
      return implies(node.left, truth, fact) || implies(node.right, truth, fact);
    if (operator === token.EqualsEqualsEqualsToken || operator === token.ExclamationEqualsEqualsToken) {
      const equal = operator === token.EqualsEqualsEqualsToken ? truth : !truth;
      if (node.right.kind === token.TrueKeyword || node.right.kind === token.FalseKeyword)
        return implies(node.left, equal === (node.right.kind === token.TrueKeyword), fact);
    }
  }
  return false;
}

function exits(node) {
  return ts.isReturnStatement(node) || ts.isThrowStatement(node)
    || (ts.isBlock(node) && node.statements.length === 1 && exits(node.statements[0]));
}

export function guarded(node, fact) {
  for (let child = node, parent = child.parent; parent; child = parent, parent = child.parent) {
    if (ts.isIfStatement(parent) || ts.isConditionalExpression(parent)) {
      const condition = ts.isIfStatement(parent) ? parent.expression : parent.condition;
      const yes = ts.isIfStatement(parent) ? parent.thenStatement : parent.whenTrue;
      const no = ts.isIfStatement(parent) ? parent.elseStatement : parent.whenFalse;
      if ((child === yes && implies(condition, true, fact)) ||
          (child === no && implies(condition, false, fact))) return true;
    }
    if (ts.isBinaryExpression(parent) && child === parent.right) {
      if ((parent.operatorToken.kind === token.AmpersandAmpersandToken && implies(parent.left, true, fact))
        || (parent.operatorToken.kind === token.BarBarToken && implies(parent.left, false, fact))) return true;
    }
    if (ts.isBlock(parent) || ts.isSourceFile(parent)) {
      const index = parent.statements.indexOf(child);
      for (const statement of parent.statements.slice(0, Math.max(0, index))) {
        if (ts.isIfStatement(statement) && exits(statement.thenStatement)
          && implies(statement.expression, false, fact)) return true;
        if (ts.isIfStatement(statement) && statement.elseStatement && exits(statement.elseStatement)
          && implies(statement.expression, true, fact)) return true;
      }
    }
  }
  return false;
}
