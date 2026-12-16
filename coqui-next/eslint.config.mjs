// Owned by lane `next-workspace` (CODEOWNERS-locked).
// Story #1575 adds the deeper adversarial checkers; this file is the baseline.
import js from "@eslint/js";
import { defineConfig } from "eslint/config";
import tseslint from "typescript-eslint";

const R3F_MESSAGE =
  "React Three Fiber is banned: the Town stage is vanilla Three.js (epic #1571).";
const DEEP_MESSAGE =
  "Import @coqui packages only by name (their public src/index.ts), never a deep path.";
const SRC_MESSAGE =
  "Never reach into another package's src/ by relative path; import it by its @coqui name.";
const CROSS_MESSAGE =
  "Never import across workspace packages by relative path; import by @coqui name.";
const HTML_MESSAGE = "dangerouslySetInnerHTML is banned: render content as React elements.";

const BASE_PATHS = [
  { name: "@react-three/fiber", message: R3F_MESSAGE },
  { name: "react-three-fiber", message: R3F_MESSAGE },
];

const BASE_PATTERNS = [
  { group: ["@react-three/*", "react-three-fiber"], message: R3F_MESSAGE },
  { regex: "^@coqui/[^/]+/.+", message: DEEP_MESSAGE },
  { regex: "^(\\.\\./)+([^./][^/]*/)+src(/|$)", message: SRC_MESSAGE },
  {
    regex: "^(\\.\\./){2,}(packages|apps|services|tools|assets|e2e)(/|$)",
    message: CROSS_MESSAGE,
  },
];

const CORE_RENDERING_PATTERN = {
  group: ["@coqui/feature-*", "@coqui/app"],
  message: "Core and rendering packages never import features or the app.",
};
const FEATURE_PATTERN = {
  group: ["@coqui/feature-*", "@coqui/app"],
  message: "A feature never imports another feature or the app.",
};
const NO_REACT_PATTERN = {
  group: ["react", "react/*", "react-dom", "react-dom/*"],
  message: "town-stage is decoupled vanilla Three.js: no React.",
};

const BASE_SYNTAX = [
  { selector: "JSXAttribute[name.name='dangerouslySetInnerHTML']", message: HTML_MESSAGE },
  { selector: "Property[key.name='dangerouslySetInnerHTML']", message: HTML_MESSAGE },
  { selector: "Property[key.value='dangerouslySetInnerHTML']", message: HTML_MESSAGE },
  { selector: "MemberExpression[property.name='dangerouslySetInnerHTML']", message: HTML_MESSAGE },
  {
    selector: "ImportExpression[source.value=/^@react-three\\//]",
    message: R3F_MESSAGE,
  },
  {
    selector: "ImportExpression[source.value=/^@coqui\\/[^/]+\\/./]",
    message: DEEP_MESSAGE,
  },
  {
    selector: "CallExpression[callee.name='require'][arguments.0.value=/^@react-three\\//]",
    message: R3F_MESSAGE,
  },
  {
    selector: "CallExpression[callee.name='require'][arguments.0.value=/^@coqui\\/[^/]+\\/./]",
    message: DEEP_MESSAGE,
  },
];

const NO_REACT_SYNTAX = [
  {
    selector: "ImportExpression[source.value=/^react(-dom)?(\\/|$)/]",
    message: NO_REACT_PATTERN.message,
  },
];

const restrictImports = (...extraPatterns) => ({
  "no-restricted-imports": [
    "error",
    { paths: BASE_PATHS, patterns: [...BASE_PATTERNS, ...extraPatterns] },
  ],
});

const restrictSyntax = (...extra) => ({
  "no-restricted-syntax": ["error", ...BASE_SYNTAX, ...extra],
});

const ALL_FILES = ["**/*.{js,mjs,cjs,jsx,ts,mts,cts,tsx}"];

export default defineConfig(
  {
    ignores: [
      "**/node_modules/**",
      "**/dist/**",
      "**/build/**",
      "**/coverage/**",
      "**/.vite/**",
      "**/playwright-report/**",
      "**/test-results/**",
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
    rules: { ...restrictImports(), ...restrictSyntax() },
  },
  {
    files: ["packages/features/**"],
    rules: { ...restrictImports(FEATURE_PATTERN), ...restrictSyntax() },
  },
  {
    files: ["packages/core/**", "packages/rendering/**"],
    rules: { ...restrictImports(CORE_RENDERING_PATTERN), ...restrictSyntax() },
  },
  {
    files: ["packages/rendering/town-stage/**"],
    rules: {
      ...restrictImports(CORE_RENDERING_PATTERN, NO_REACT_PATTERN),
      ...restrictSyntax(...NO_REACT_SYNTAX),
    },
  },
);
