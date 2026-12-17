// Owned by lane `next-workspace` (CODEOWNERS-locked).
// Story #1575 adds the deeper adversarial checkers; this file is the baseline.
import js from "@eslint/js";
import { spawnSync } from "node:child_process";
import { readdirSync, readFileSync } from "node:fs";
import path from "node:path";
import process from "node:process";
import { fileURLToPath } from "node:url";
import { defineConfig } from "eslint/config";
import tseslint from "typescript-eslint";

const R3F_MESSAGE =
  "React Three Fiber is banned: the Town stage is vanilla Three.js (epic #1571).";
const DEEP_MESSAGE =
  "Import @coqui packages only by name (their public src/index.ts), never a deep path.";
// The banned names are assembled from parts so this file does not trip its own token ban.
const DANGEROUS = ["dangerously", "SetInnerHTML"].join("");
const HTML_KEY = ["__", "html"].join("");
const HTML_MESSAGE = `Raw HTML injection (${DANGEROUS} / ${HTML_KEY}) is banned.`;
const DYNAMIC_MESSAGE =
  "Dynamic import/require specifiers must be static strings so package boundaries can be checked.";

// Token bans for raw HTML injection: identifiers, JSX names, string and template text.
const htmlTokens = (name) => [
  `Identifier[name='${name}']`,
  `JSXIdentifier[name='${name}']`,
  `Literal[value=/^${name}$/]`,
  `TemplateElement[value.raw=/^${name}$/]`,
];
const HTML_SYNTAX = [...htmlTokens(DANGEROUS), ...htmlTokens(HTML_KEY)].map(
  (selector) => ({ selector, message: HTML_MESSAGE }),
);

// Package root of a path relative to coqui-next/ ("" is the workspace root).
const packageRoot = (rel) => {
  const seg = rel.split("/");
  if (seg[0] === "packages" && ["core", "rendering", "features"].includes(seg[1] ?? ""))
    return seg.slice(0, 3).join("/");
  if (["apps", "assets", "services", "tools", "e2e"].includes(seg[0] ?? ""))
    return seg.slice(0, 2).join("/");
  return "";
};

// `pnpm run check:lint` calls this. It lints one workspace package per fresh ESLint process so typed
// linting never holds every package's TypeScript program in one heap (a single `eslint .` ran out of
// memory on CI, #1696). ESLint itself reads only the default export.
export async function lintWorkspace() {
  const root = import.meta.dirname;
  const { ESLint } = await import("eslint");
  const eslint = new ESLint({ cwd: root });
  const found = [];
  const walk = (dir) => {
    for (const entry of readdirSync(path.join(root, dir), { withFileTypes: true })) {
      if (entry.name === "node_modules" || entry.name === ".git") continue;
      const rel = dir ? `${dir}/${entry.name}` : entry.name;
      if (entry.isDirectory()) walk(rel);
      else if (entry.isFile() && /\.(?:js|mjs|cjs|jsx|ts|mts|cts|tsx)$/.test(entry.name)) found.push(rel);
    }
  };
  walk("");
  const groups = new Map();
  let eligible = 0;
  for (const rel of found) {
    if (await eslint.isPathIgnored(rel)) continue;
    eligible += 1;
    const key = packageRoot(rel);
    groups.set(key, [...(groups.get(key) ?? []), rel]);
  }
  const eslintPkg = fileURLToPath(import.meta.resolve("eslint/package.json"));
  const { bin } = JSON.parse(readFileSync(eslintPkg, "utf8"));
  const eslintBin = path.join(path.dirname(eslintPkg), typeof bin === "string" ? bin : bin.eslint);
  const failed = [];
  let total = 0;
  for (const key of [...groups.keys()].sort()) {
    const files = groups.get(key);
    const name = key || "(root)";
    total += files.length;
    process.stdout.write(`check:lint: ${name} (${files.length} files)\n`);
    const run = spawnSync(process.execPath, [eslintBin, "--max-warnings=0", "--", ...files], {
      cwd: root,
      stdio: "inherit",
      env: process.env,
    });
    if (run.status !== 0 || run.error) failed.push(name);
  }
  process.stdout.write(
    `check:lint: ${groups.size} partitions, ${total} files, failed: ${failed.join(", ") || "none"}\n`,
  );
  if (failed.length > 0 || total === 0 || total !== eligible) process.exitCode = 1;
}

// The one import rule: static specifiers only, and the package boundaries of the workspace.
const importBoundaries = {
  meta: { type: "problem", schema: [] },
  create(context) {
    const rel = path.relative(import.meta.dirname, context.filename).split(path.sep).join("/");
    const from = packageRoot(rel);
    const inArea = (prefix) => from === prefix || from.startsWith(`${prefix}/`);
    const isFeature = from.startsWith("packages/features/");
    const isCoreOrRendering =
      from.startsWith("packages/core/") || from.startsWith("packages/rendering/");
    const isTownStage = from === "packages/rendering/town-stage" || inArea("packages/rendering/town-stage");

    // String literal or template literal without expressions -> its value, else null.
    const staticValue = (node) => {
      if (node?.type === "Literal" && typeof node.value === "string") return node.value;
      if (node?.type === "TemplateLiteral" && node.expressions.length === 0)
        return node.quasis[0]?.value.cooked ?? null;
      return null;
    };

    const check = (node, spec) => {
      const report = (message) => context.report({ node, message });
      const BYPASS =
        "Imports through node_modules or by absolute path are banned; import the package by its @coqui name.";
      if (/^(\/|[A-Za-z]:[\\/]|\\\\|file:)/.test(spec)) return report(BYPASS);
      if (spec.startsWith(".")) {
        const target = path.posix.normalize(
          path.posix.join(path.posix.dirname(rel), spec.split("\\").join("/")),
        );
        if ([...spec.split(/[\\/]/), ...target.split("/")].includes("node_modules"))
          return report(BYPASS);
        if (target === ".." || target.startsWith("../"))
          return report("Relative import escapes coqui-next/.");
        const to = packageRoot(target);
        if (to !== from)
          report(
            `Relative import crosses a package boundary (${from || "root"} -> ${to || "root"}); import the other package by its @coqui name.`,
          );
        return undefined;
      }
      if (spec === "@react-three" || spec.startsWith("@react-three/") || spec === "react-three-fiber" || spec.startsWith("react-three-fiber/"))
        report(R3F_MESSAGE);
      if (/^@coqui\/[^/]+\/./.test(spec)) report(DEEP_MESSAGE);
      if ((isFeature || isCoreOrRendering) && (/^@coqui\/feature-/.test(spec) || spec === "@coqui/app"))
        report(
          isFeature
            ? "A feature never imports another feature or the app."
            : "Core and rendering packages never import features or the app.",
        );
      if (isTownStage && /^react(-dom)?(\/|$)/.test(spec))
        report("town-stage is decoupled vanilla Three.js: no React.");
      return undefined;
    };

    // `dynamic` specifiers (import(), require()) must be static; others always are strings.
    const visit = (node, source, dynamic) => {
      const spec = staticValue(source);
      if (spec === null) {
        if (dynamic) context.report({ node, message: DYNAMIC_MESSAGE });
        return;
      }
      check(node, spec);
    };

    return {
      ImportDeclaration: (n) => visit(n, n.source, false),
      ExportNamedDeclaration: (n) => n.source && visit(n, n.source, false),
      ExportAllDeclaration: (n) => visit(n, n.source, false),
      ImportExpression: (n) => visit(n, n.source, true),
      TSImportType: (n) => visit(n, n.argument?.literal ?? n.argument, false),
      TSExternalModuleReference: (n) => visit(n, n.expression, false),
      CallExpression(n) {
        const c = n.callee;
        const isRequire =
          (c.type === "Identifier" && c.name === "require") ||
          (c.type === "MemberExpression" &&
            c.object.type === "Identifier" &&
            c.object.name === "module" &&
            (c.computed
              ? staticValue(c.property) === "require"
              : c.property.type === "Identifier" && c.property.name === "require"));
        if (isRequire) visit(n, n.arguments[0], true);
        // Vite's import.meta.glob(pattern | [patterns]): each static pattern is checked like a specifier.
        const isGlob =
          c.type === "MemberExpression" &&
          c.object.type === "MetaProperty" &&
          !c.computed &&
          c.property.type === "Identifier" &&
          c.property.name === "glob";
        if (isGlob) {
          const arg = n.arguments[0];
          const list = arg?.type === "ArrayExpression" ? arg.elements : [arg];
          for (const el of list) {
            const v = staticValue(el);
            if (v === null) context.report({ node: n, message: DYNAMIC_MESSAGE });
            else check(n, v.replace(/^!/, ""));
          }
        }
      },
    };
  },
};

const OUTPUTS = "{dist,build,coverage,.vite,playwright-report,test-results}";
const ALL_FILES = ["**/*.{js,mjs,cjs,jsx,ts,mts,cts,tsx}"];

export default defineConfig(
  {
    ignores: [
      "**/node_modules/**",
      // Build outputs, only at package roots (never swallow a source folder named build/ or dist/).
      `packages/*/*/${OUTPUTS}/**`,
      `{apps,assets,services,tools,e2e}/*/${OUTPUTS}/**`,
      "apps/coqui/android/**",
      "apps/coqui/ios/**",
    ],
  },
  {
    linterOptions: { noInlineConfig: true, reportUnusedDisableDirectives: "error" },
  },
  js.configs.recommended,
  {
    files: ["**/*.{ts,tsx,mts,cts}"],
    extends: [tseslint.configs.strictTypeChecked],
    languageOptions: {
      parserOptions: { projectService: true, tsconfigRootDir: import.meta.dirname },
    },
    rules: {
      "@typescript-eslint/no-explicit-any": [
        "error",
        { fixToUnknown: false, ignoreRestArgs: false },
      ],
      "@typescript-eslint/no-unsafe-argument": "error",
      "@typescript-eslint/no-unsafe-assignment": "error",
      "@typescript-eslint/no-unsafe-call": "error",
      "@typescript-eslint/no-unsafe-member-access": "error",
      "@typescript-eslint/no-unsafe-return": "error",
      "@typescript-eslint/no-unsafe-declaration-merging": "error",
      "@typescript-eslint/no-unsafe-function-type": "error",
      "@typescript-eslint/no-unsafe-enum-comparison": "error",
      "@typescript-eslint/no-unsafe-unary-minus": "error",
      "@typescript-eslint/ban-ts-comment": [
        "error",
        {
          "ts-expect-error": "allow-with-description",
          "ts-ignore": true,
          "ts-nocheck": true,
          "ts-check": false,
          minimumDescriptionLength: 10,
        },
      ],
      "@typescript-eslint/consistent-type-imports": "error",
      "@typescript-eslint/no-non-null-assertion": "error",
    },
  },
  {
    files: ["**/*.{js,mjs,cjs,jsx}"],
    extends: [tseslint.configs.disableTypeChecked],
  },
  {
    files: ["**/*.jsx"],
    languageOptions: { parserOptions: { ecmaFeatures: { jsx: true } } },
  },
  {
    files: ALL_FILES,
    plugins: { coqui: { rules: { "import-boundaries": importBoundaries } } },
    rules: {
      "coqui/import-boundaries": "error",
      "no-restricted-syntax": ["error", ...HTML_SYNTAX],
    },
  },
);
