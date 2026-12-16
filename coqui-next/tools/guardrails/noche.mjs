import ts from "typescript";
import { cssDeclarations, decodeEntities, htmlTokens } from "./markup.mjs";
import { folded, lineAt, memberName, production, propertyName, scriptTrees, unwrap, walk, within } from "./workspace.mjs";

const colorLiteral = /(?<![\w#])#(?:[\da-f]{8}|[\da-f]{6}|[\da-f]{4}|[\da-f]{3})(?![\w-])|\b(?:rgb|hsl)a?\([^)]*\)/gi;
const colorProperty = /color|fill|stroke|background|border|shadow|outline|decoration|emissive|specular/i;
const colorSlot = /(?:color|emissive|specular|background|fill|stroke|tint)$/i;
const fontProperty = /^(?:font|font-?family|font-?size)$/i;
const namedRed = /(?<![\w-])(?:red|darkred|firebrick|crimson|indianred|tomato|orangered|maroon|lightcoral|salmon)(?![\w-])/i;
// CSS named colors, excluding context-dependent keywords like currentColor.
const namedColors = new Set([
  "aliceblue antiquewhite aqua aquamarine azure beige bisque black blanchedalmond blue blueviolet brown burlywood",
  "cadetblue chartreuse chocolate coral cornflowerblue cornsilk crimson cyan darkblue darkcyan darkgoldenrod",
  "darkgray darkgreen darkgrey darkkhaki darkmagenta darkolivegreen darkorange darkorchid darkred darksalmon",
  "darkseagreen darkslateblue darkslategray darkslategrey darkturquoise darkviolet deeppink deepskyblue dimgray",
  "dimgrey dodgerblue firebrick floralwhite forestgreen fuchsia gainsboro ghostwhite gold goldenrod gray green",
  "greenyellow grey honeydew hotpink indianred indigo ivory khaki lavender lavenderblush lawngreen lemonchiffon",
  "lightblue lightcoral lightcyan lightgoldenrodyellow lightgray lightgreen lightgrey lightpink lightsalmon",
  "lightseagreen lightskyblue lightslategray lightslategrey lightsteelblue lightyellow lime limegreen linen magenta",
  "maroon mediumaquamarine mediumblue mediumorchid mediumpurple mediumseagreen mediumslateblue mediumspringgreen",
  "mediumturquoise mediumvioletred midnightblue mintcream mistyrose moccasin navajowhite navy oldlace olive",
  "olivedrab orange orangered orchid palegoldenrod palegreen paleturquoise palevioletred papayawhip peachpuff",
  "peru pink plum powderblue purple rebeccapurple red rosybrown royalblue saddlebrown salmon sandybrown seagreen",
  "seashell sienna silver skyblue slateblue slategray slategrey snow springgreen steelblue tan teal thistle",
  "tomato turquoise violet wheat white whitesmoke yellow yellowgreen",
].join(" ").split(" "));
const nextToken = /\bvar\(\s*--(?:(?:coqui|noche)-)?(?:colou?rs?-)?(?:next(?:-action)?|orange)\s*[,)]/i;
const orangeClass = /^(?:(?:noche-)?next-action|(?:noche-)?(?:button|cta)-(?:next|primary)|bg-(?:(?:noche-)?next|orange(?:-\d+)?))$/i;
const redClass = /^(?:(?:bg|text|border|fill|stroke|outline|ring)-red(?:-\d+)?|(?:noche-)?(?:bg|text)-danger)$/i;
const mapClass = /^(?:noche-)?map-disc$/i;
const mapTag = /(?:^|\.)(?:Noche)?MapDisc$/;
const nextTag = /(?:^|\.)(?:(?:Noche)?Next(?:Action|Button)|PrimaryAction)$/;

function hue(red, green, blue) {
  const max = Math.max(red, green, blue);
  const min = Math.min(red, green, blue);
  if (max < 30 || max - min < 20 || (max - min) / max < 0.24) return undefined;
  if (max === red) return (60 * (green - blue) / (max - min) + 360) % 360;
  if (max === green) return 120 + 60 * (blue - red) / (max - min);
  return 240 + 60 * (red - green) / (max - min);
}

function colorHue(color) {
  if (color.startsWith("#")) {
    let hex = color.slice(1);
    if (hex.length === 3 || hex.length === 4) hex = [...hex].map((digit) => digit + digit).join("");
    if (hex.length === 8 && hex.endsWith("00")) return undefined;
    return hue(...[0, 2, 4].map((start) => parseInt(hex.slice(start, start + 2), 16)));
  }
  const [prefix, input] = color.split("(");
  const fields = input.slice(0, -1).split(/[,\s/]+/).filter(Boolean);
  if (fields.length < 3 || (fields.length > 3 && parseFloat(fields[3]) === 0)) return undefined;
  if (/^hsl/i.test(prefix)) {
    if (parseFloat(fields[1]) < 24 || parseFloat(fields[2]) < 10) return undefined;
    const unit = /turn$/.test(fields[0]) ? 360 : /grad$/.test(fields[0]) ? 0.9 :
      /rad$/.test(fields[0]) ? 180 / Math.PI : 1;
    return (parseFloat(fields[0]) * unit % 360 + 360) % 360;
  }
  return hue(...fields.slice(0, 3).map((part) => parseFloat(part) * (part.endsWith("%") ? 2.55 : 1)));
}

function styleValue(value, property, ui, report) {
  // CSS url() fragments are references rather than colors.
  const paint = value.replace(/\burl\([^)]*\)/gi, "");
  const literals = [...paint.matchAll(colorLiteral)].map(([color]) => color);
  const inColor = colorProperty.test(property) || property.startsWith("--");
  const named = inColor && (paint.toLowerCase().match(/[\w-]+/g) ?? []).some((word) => namedColors.has(word));
  if (!ui && (literals.length || named))
    report("color", "Use a Noche color token in place of a raw color.");
  const hues = literals.map(colorHue);
  if (hues.some((angle) => angle !== undefined && (angle < 15 || angle >= 345))
    || (inColor && namedRed.test(paint))
    || /var\(--(?:noche-)?(?:color-)?red\b/i.test(value))
    report("red", "Noche forbids red.");
  const font = value.replace(/var\([^(),]+\)/g, "var()").trim();
  if (!ui && fontProperty.test(property) && !/^(?:inherit|unset|initial|revert(?:-layer)?|var\(\)(?:\s+var\(\))*)$/i.test(font))
    report("font", "Use Noche typography tokens for font families and sizes.");
  return nextToken.test(value) || (inColor && /(?<![\w-])(?:dark)?orange(?![\w-])/i.test(paint))
    || hues.some((angle) => angle !== undefined && angle >= 15 && angle < 50);
}

function tokenExpression(node) {
  const name = node && memberName(node);
  if (!name || !node.expression) return false;
  const context = memberName(node.expression) ?? "";
  return /^(?:next|orange)$/i.test(name) && /^(?:NocheColou?rs|colou?rs|palette|tokens)$/i.test(context);
}

// Recognize Three.js color contexts before interpreting literals. A label saying
// "red", a Map.set key and a bit mask are not color declarations.
function colorInput(node) {
  if (ts.isCallExpression(node) || ts.isNewExpression(node)) {
    const name = memberName(node.expression);
    const setter = name === "set" && colorSlot.test(memberName(node.expression.expression) ?? "");
    if (!setter && !/^(?:Color|setHex|setColor|setClearColor|setStyle|setRGB|Fog|FogExp2|\w*Light)$/.test(name ?? ""))
      return undefined;
    const args = node.arguments ?? [];
    if ((setter || name === "Color" || name === "setRGB") && args.length >= 3) {
      const channels = args.slice(0, 3).map(unwrap);
      if (!channels.every(ts.isNumericLiteral)) return undefined;
      return "rgb(" + channels.map((channel) => Number(channel.text) * 255).join(" ") + ")";
    }
    return unwrap(args[0]);
  }
  if (ts.isBinaryExpression(node) && node.operatorToken.kind === ts.SyntaxKind.EqualsToken
      && colorSlot.test(memberName(node.left) ?? "")) return unwrap(node.right);
  if ((ts.isPropertyAssignment(node) || ts.isVariableDeclaration(node) || ts.isJsxAttribute(node))
      && colorSlot.test(propertyName(node.name) ?? "")) {
    const value = node.initializer;
    return unwrap(value && ts.isJsxExpression(value) ? value.expression : value);
  }
  return undefined;
}

function colorValue(node) {
  const input = colorInput(node);
  if (typeof input === "string" || !input) return input;
  if (!ts.isNumericLiteral(input)) return folded(input);
  // Outside color calls a decimal integer can be a palette index or ID.
  if (!ts.isCallExpression(node) && !ts.isNewExpression(node) && !/^0x/i.test(input.getText())) return undefined;
  const value = Number(input.text);
  if (Number.isInteger(value) && value >= 0 && value <= 0xffffff)
    return "#" + value.toString(16).padStart(6, "0");
}

function cssCheck(text, ui, at, orangeClasses) {
  const groups = new Map();
  for (const declaration of cssDeclarations(text)) {
    const { value, property, offset, scopes } = declaration;
    const orange = styleValue(value, property, ui, at(offset));
    if (!orange || property.startsWith("--")) continue;
    const selector = scopes.filter((scope) => !scope.startsWith("@")).at(-1);
    if (!selector) continue;
    for (const item of selector.split(",")) {
      const classes = [...item.matchAll(/\.([\w-]+)/g)].map(([, name]) => name);
      const target = classes.at(-1) ?? item.trim().replace(/:[\w-]+(?:\([^)]*\))?/g, "");
      if (mapClass.test(target)) continue;
      if (classes.length) orangeClasses.add(target);
      const group = classes.length > 1 ? classes.slice(0, -1).join(".") : "";
      if (!groups.has(group)) groups.set(group, new Set());
      const actions = groups.get(group);
      if (!actions.has(target) && actions.size)
        at(offset)("orange", "A screen may style only one orange next action.");
      actions.add(target);
    }
  }
}

function jsxTag(node) {
  const tag = ts.isJsxElement(node) ? node.openingElement.tagName : node.tagName;
  return tag?.getText() ?? "";
}

const voidElement = /^(?:area|base|br|col|embed|hr|img|input|link|meta|param|source|track|wbr)$/;

function htmlCheck(text, ui, at, orangeClasses) {
  const stack = [];
  const page = new Set();
  for (const { tag, closing, attributes, offset } of htmlTokens(text)) {
    if (!tag) continue;
    if (closing) {
      const index = stack.findLastIndex((frame) => frame.tag === tag);
      if (index >= 0) stack.length = index;
      continue;
    }
    const parent = stack.at(-1);
    const boundary = tag === "main" || tag === "dialog" || attributes.has("data-screen");
    const screen = boundary ? new Set() : parent?.screen ?? page;
    const classes = (attributes.get("class") ?? "").split(/\s+/);
    const map = classes.some((name) => mapClass.test(name)) || (!boundary && parent?.map);
    const control = ["button", "a", "input"].includes(tag) || attributes.get("role") === "button"
      || attributes.has("onclick");
    const action = control ? offset : boundary ? undefined : parent?.action;
    if (!voidElement.test(tag)) stack.push({ tag, screen, map, action });

    const report = at(offset);
    if (classes.some((name) => redClass.test(name))) report("red", "Noche forbids red.");
    let orange = classes.some((name) => orangeClass.test(name) || orangeClasses.has(name))
      || /^(?:next|orange|primary)$/.test(attributes.get("data-variant") ?? "");
    for (const { property, value } of cssDeclarations(attributes.get("style") ?? "")) {
      if (styleValue(value, property, ui, report) && !property.startsWith("--")) orange = true;
    }
    for (const name of ["color", "bgcolor", "fill", "stroke", "stop-color", "font-size", "font-family"]) {
      if (attributes.has(name) && styleValue(attributes.get(name), name, ui, report)) orange = true;
    }
    if (!orange || map) continue;
    if (action === undefined) report("orange", "Orange belongs to the next-action control or the Map disc.");
    else {
      if (screen.size && !screen.has(action)) report("orange", "A screen may show only one orange next action.");
      screen.add(action);
    }
  }
}

function screenOf(element) {
  let screen = element;
  for (let node = element.parent; node; node = node.parent) {
    if (ts.isJsxElement(node) || ts.isJsxFragment(node)) screen = node;
    if (ts.isFunctionLike(node)) break;
  }
  return screen;
}

function enclosingElement(node) {
  for (; node && !ts.isFunctionLike(node); node = node.parent) {
    if (ts.isJsxElement(node) || ts.isJsxSelfClosingElement(node)) return node;
  }
  return undefined;
}

function owningControl(element) {
  for (let current = element; current; current = enclosingElement(current.parent)) {
    const tag = jsxTag(current);
    if (mapTag.test(tag) || nextTag.test(tag) || ["button", "a", "input"].includes(tag)
        || /(?:Button|Link)$/.test(tag)) return current;
    const opening = ts.isJsxElement(current) ? current.openingElement : current;
    for (const attr of opening.attributes.properties) {
      if (!ts.isJsxAttribute(attr)) continue;
      const name = propertyName(attr.name);
      if (name === "onClick") return current;
      const value = attr.initializer;
      if (name === "role" && folded(value && ts.isJsxExpression(value) ? value.expression : value) === "button")
        return current;
    }
  }
  // A custom component can receive its own action props. Wrapping ordinary
  // text in a layout component does not give that text an action.
  return /^[A-Z]/.test(jsxTag(element)) ? element : undefined;
}

function scriptCheck(tree, ui, at, orangeClasses) {
  const screens = new Map();
  function useOrange(descendant) {
    if (!descendant) return;
    const element = owningControl(descendant);
    if (!element) return at(descendant.getStart(tree))("orange", "Orange belongs to the next-action control or the Map disc.");
    if (mapTag.test(jsxTag(element))) return;
    const screen = screenOf(element);
    if (!screens.has(screen)) screens.set(screen, new Set());
    const actions = screens.get(screen);
    if (!actions.has(element) && actions.size)
      at(element.getStart(tree))("orange", "A screen may show only one orange next action.");
    actions.add(element);
  }
  walk(tree, (node) => {
    const report = at(node.getStart(tree));
    const color = colorValue(node);
    if (color && styleValue(color, "color", ui, report)) useOrange(enclosingElement(node));
    const value = folded(node);
    if (ts.isJsxElement(node) || ts.isJsxSelfClosingElement(node)) {
      const tag = jsxTag(node);
      if (nextTag.test(tag)) useOrange(node);
      if (tag === "style" && ts.isJsxElement(node)) {
        for (const child of node.children) {
          const css = ts.isJsxText(child) ? child.text : ts.isJsxExpression(child) ? folded(child.expression) : undefined;
          if (css) cssCheck(css, ui, (offset) => at(child.getStart(tree) + offset), orangeClasses);
        }
      }
    }
    if (ts.isJsxAttribute(node)) {
      const name = propertyName(node.name) ?? "";
      const attribute = node.initializer;
      const expression = attribute && ts.isJsxExpression(attribute) ? attribute.expression : attribute;
      const string = attribute && ts.isStringLiteral(attribute) ? decodeEntities(attribute.text) : folded(expression);
      const element = enclosingElement(node);
      if (string !== undefined && /^(?:className|class)$/.test(name)) {
        const classes = string.split(/\s+/);
        if (classes.some((item) => redClass.test(item))) report("red", "Noche forbids red.");
        if (!classes.some((item) => mapClass.test(item))
          && classes.some((item) => orangeClass.test(item) || orangeClasses.has(item))) useOrange(element);
      }
      if (string !== undefined && /^(?:tone|kind|variant|data-variant|color|colour)$/.test(name)) {
        if (/^(?:next|orange|primary)$/.test(string)) useOrange(element);
        if (namedRed.test(string)) report("red", "Noche forbids red.");
      }
      if (name === "style" && string !== undefined) {
        for (const item of cssDeclarations(string))
          if (styleValue(item.value, item.property, ui, report)) useOrange(element);
      }
      if (colorProperty.test(name) || fontProperty.test(name)) {
        if (string !== undefined && styleValue(string, name, ui, report)) useOrange(element);
        if (!ui && fontProperty.test(name) && expression && ts.isNumericLiteral(expression))
          report("font", "Use Noche typography tokens for font families and sizes.");
      }
    }
    if (ts.isTaggedTemplateExpression(node) && /^(?:css|styled)$/.test(memberName(node.tag) ?? "")) {
      const css = folded(node.template) ?? node.template.getText().slice(1, -1).replace(/\$\{[^}]*\}/g, "var(--dynamic)");
      cssCheck(css, ui, (offset) => at(node.template.getStart(tree) + 1 + offset), orangeClasses);
    }
    const styleAssignment = ts.isBinaryExpression(node) && node.operatorToken.kind === ts.SyntaxKind.EqualsToken
      && node.left.expression && memberName(node.left.expression) === "style";
    if (ts.isPropertyAssignment(node) || styleAssignment) {
      const name = (styleAssignment ? memberName(node.left) : propertyName(node.name)) ?? "";
      const valueNode = styleAssignment ? node.right : node.initializer;
      const string = folded(valueNode);
      const styleName = memberName(valueNode);
      if (string !== undefined) {
        if (styleValue(string, name, ui, report)) useOrange(enclosingElement(node));
      } else if (!ui && fontProperty.test(name) && !/^(?:font|type|nochetype|typography|tokens)/i.test(
        memberName(valueNode.expression ?? valueNode) ?? "")) {
        report("font", "Use Noche typography tokens for font families and sizes.");
      }
      if (colorProperty.test(name) && /^red$/i.test(styleName ?? ""))
        report("red", "Noche forbids red.");
    }
    if (tokenExpression(node)) useOrange(enclosingElement(node));
    if (value !== undefined && !ts.isImportDeclaration(node.parent) && !ts.isExportDeclaration(node.parent)
      && !ts.isPropertyAssignment(node.parent) && !ts.isJsxAttribute(node.parent)) {
      if (styleValue(value, ui && value.trim() === "red" ? "color" : "", ui, report))
        useOrange(enclosingElement(node));
    }
  });
}

export function noche(workspace, emit) {
  const orangeClasses = new Set();
  const files = [...workspace.files].filter(([file]) => production(file, workspace.owner(file)));
  const isUI = (file) => within(file, "packages/core/ui");
  const at = (file, line) => (offset) => (rule, message) => emit(file, line(offset), "noche." + rule, message);
  for (const [file, text] of files) {
    if (/\.css$/i.test(file)) cssCheck(text, isUI(file),
      at(file, (offset) => text.slice(0, offset).split(/\r\n|\n|\r/).length), orangeClasses);
    if (/\.html$/i.test(file)) {
      for (const { css, offset } of htmlTokens(text))
        if (css !== undefined) cssCheck(css, isUI(file), at(file, (pos) =>
          text.slice(0, offset + pos).split(/\r\n|\n|\r/).length), orangeClasses);
    }
  }
  for (const [file, text] of files) {
    if (/\.html$/i.test(file)) htmlCheck(text, isUI(file),
      at(file, (offset) => text.slice(0, offset).split(/\r\n|\n|\r/).length), orangeClasses);
  }
  for (const [file, tree] of scriptTrees(files, emit)) {
    scriptCheck(tree, isUI(file), at(file, (offset) => lineAt(tree, offset)), orangeClasses);
  }
}
