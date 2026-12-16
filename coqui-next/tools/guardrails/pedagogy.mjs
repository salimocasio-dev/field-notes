import ts from "typescript";
import { decodeEntities, htmlTokens } from "./markup.mjs";
import { folded, lineAt, production, script, source, walk, within } from "./workspace.mjs";

const entry = "apps/coqui/index.html";
const pet = /(?<![\p{L}\p{M}\p{N}_])(?:mi\s+amor|nene|nena|cariño)(?![\p{L}\p{M}\p{N}_])/iu;
const honor = /(?<![\p{L}\p{M}\p{N}])(?:i[\s_-]+said[\s_-]+it|swipe[\s_-]+to[\s_-]+rate)(?![\p{L}\p{M}\p{N}])/iu;

function inspect(value, report) {
  const authored = value.normalize("NFC");
  if (pet.test(authored)) report("pet-name", "Forbidden pet name in authored content.");
  if (honor.test(authored)) report("honor", "Learners cannot verify speech or rate recall themselves.");
}

function checkEntry(text, emit) {
  let html;
  let inHead = false;
  let sawHead = false;
  let sawBody = false;
  let meta;
  for (const { tag, closing, attributes, offset } of htmlTokens(text)) {
    if (tag === "html" && !closing && !html && !sawHead && !sawBody) html = { attributes, offset };
    if (inHead && ((!closing && tag && !["base", "link", "meta", "title", "noscript", "noframes", "style",
      "script", "template", "head"].includes(tag)) || (!tag && text.slice(offset).match(/^[^<]*/)?.[0].trim()))) {
      inHead = false;
      sawBody = true;
    }
    if (tag === "body" && !closing) {
      sawBody = true;
      inHead = false;
    }
    if (tag === "head") {
      if (!closing && !sawHead && !sawBody) {
        inHead = true;
        sawHead = true;
      } else {
        inHead = false;
      }
    }
    if (inHead && tag === "meta" && !closing && attributes.get("name")?.toLowerCase() === "google")
      meta ||= attributes.get("content")?.toLowerCase() === "notranslate";
  }
  if (html?.attributes.get("translate")?.toLowerCase() !== "no")
    emit(entry, 1, "pedagogy.translate", 'The HTML root must set translate="no".');
  if (!meta) emit(entry, 1, "pedagogy.notranslate", "The head must contain the Google notranslate meta tag.");
}

function jsxText(node) {
  if (ts.isJsxText(node)) return decodeEntities(node.text);
  if (ts.isJsxExpression(node)) return folded(node.expression) ?? " ";
  if (ts.isJsxElement(node) || ts.isJsxFragment(node)) return node.children.map(jsxText).join("");
  return " ";
}

function inspectScript(tree, reportAt) {
  walk(tree, (node) => {
    if (ts.isJsxAttribute(node) && node.name.getText(tree).toLowerCase() === "translate") {
      const value = node.initializer;
      const flag = folded(value && ts.isJsxExpression(value) ? value.expression : value);
      if (flag?.toLowerCase() !== "no")
        reportAt(node.getStart(tree))("translate", "Do not re-enable browser translation in a subtree.");
    }
    if (node.parent && (ts.isImportDeclaration(node.parent) || ts.isExportDeclaration(node.parent)) &&
      node.parent.moduleSpecifier === node) return;
    if (ts.isIdentifier(node) && /^(?:iSaidIt|swipeToRate)$/i.test(node.text)) {
      reportAt(node.getStart(tree))("honor", "Learners cannot verify speech or rate recall themselves.");
      return;
    }
    const value = folded(node);
    if (value !== undefined) {
      const label = ts.isStringLiteral(node) && ts.isJsxAttribute(node.parent) ? decodeEntities(value) : value;
      inspect(label, reportAt(node.getStart(tree)));
    }
    if (ts.isJsxElement(node) || ts.isJsxFragment(node))
      inspect(jsxText(node), reportAt(node.getStart(tree)));
  });
}

export function pedagogy(workspace, emit, directories) {
  const { files, owner } = workspace;
  if (directories?.includes("apps/coqui") || [...files.keys()].some((file) => within(file, "apps/coqui"))) {
    if (!files.has(entry)) emit(entry, 1, "pedagogy.translate", "The app requires an HTML entry point.");
    else checkEntry(files.get(entry), emit);
  }
  for (const [file, text] of files) {
    if (!production(file, owner(file)) || !(script.test(file) || /\.(?:json|html)$/i.test(file))) continue;
    if (file === "package.json" || file.endsWith("/package.json") || /(?:^|\/)tsconfig[^/]*\.json$/.test(file)) continue;
    const tree = script.test(file) ? source(file, text, emit) : undefined;
    const reportAt = (offset) => (rule, message) => emit(file,
      tree ? lineAt(tree, offset) : text.slice(0, offset).split(/\r\n|\n|\r/).length,
      "pedagogy." + rule, message);
    if (tree) {
      inspectScript(tree, reportAt);
    } else if (file.endsWith(".json")) {
      try {
        JSON.parse(text);
      } catch {
        emit(file, 1, "pedagogy.json", "Cannot parse authored JSON.");
        continue;
      }
      for (const match of text.matchAll(/"(?:\\.|[^"\\])*"(\s*:)?/g))
        if (!match[1]) inspect(JSON.parse(match[0]), reportAt(match.index));
    } else {
      // Inline emphasis can split one visible label across several text nodes.
      let label = "";
      let start = 0;
      const flush = () => {
        if (label.trim()) inspect(label, reportAt(start));
        label = "";
      };
      for (const token of htmlTokens(text)) {
        if (token.script !== undefined) {
          const line = text.slice(0, token.offset).split(/\r\n|\n|\r/).length;
          const inline = source(file + ".js", token.script, (_, row, rule, message) =>
            emit(file, line + row - 1, rule, message));
          inspectScript(inline, (offset) => reportAt(token.offset + offset));
        }
        if (token.attributes.has("translate") && token.attributes.get("translate").toLowerCase() !== "no")
          reportAt(token.offset)("translate", "Do not re-enable browser translation in a subtree.");
        // Hosted YouTube captions have no authored text. Their URL and caption
        // options therefore need no content exemption or special marker.
        if (token.tag && !/^(?:a|b|i|u|em|strong|span|small|mark|s|sub|sup|code)$/.test(token.tag)) flush();
        if (!label) start = token.offset;
        label += token.text;
        for (const key of ["aria-label", "title", "placeholder", "alt", "label", "value"])
          inspect(token.attributes.get(key) ?? "", reportAt(token.offset));
      }
      flush();
    }
  }
}
