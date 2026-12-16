# Coquí migration guardrails

From `coqui-next/`, run `pnpm check:<name>` or `pnpm --filter @coqui/guardrails test`. The CLI works from any directory. Exit codes are 0 for success, 1 for policy violations and 2 for invocation or input errors. Diagnostics include the workspace-relative path, line and rule.

| Check | Scope |
| --- | --- |
| `lanes` | Package manifests and source ownership from the repo's `tools/lanes.json`, including source roots without a manifest. The repo's Python lane check handles branch diffs. |
| `boundaries` | Library exports, manifests, TypeScript aliases, static module references, Vite asset URLs and CSS imports. Use public package names or package-local relative paths. Vite globs use the importing file as their base and accept static options that preserve it. |
| `strict` | TypeScript syntax, type-check settings and TS/ESLint suppressions, including triple-slash TS directives. The root typecheck and lint scripts also run their type-aware rules. |
| `size` | Every production `.ts`, `.tsx`, `.mts` and `.cts` file, with a hard limit of 1,500 physical lines. |
| `noche` | CSS, HTML styles and authored script styles, including JSX styling attributes and Three.js color calls with named, packed or RGB inputs. Use Noche tokens for paint and typography outside `packages/core/ui`, including when the paint value is a CSS named color. |
| `motion` | CSS and HTML animation, transitions and smooth scrolling plus scripted motion. Put motion under the OS no-preference query or supply a reduce override that wins the CSS cascade. Guard scripted motion with `matchMedia` or an imported `useReducedMotion` from the UI package. |
| `pedagogy` | Translation protection on the app's HTML entry and throughout HTML and JSX subtrees. Authored text checks cover scripts, HTML and JSON, including encoded labels and text split across inline tags. Hosted YouTube captions and word-tap meanings keep working. |
| `release` | Client-exposed `VITE_*` secret names in source, env files and Vite config, and QA hook markers in production or emitted scripts and HTML. Use tests or `import.meta.env.DEV` for QA hooks. Build first and run the check again to scan package-root `dist/` and `build/`. |

Production checks include all of `src/`, including directories named `build` and `test`. Package-root generated outputs and native hosts follow the workspace ESLint ignore policy, with the release bundle scan described above.

For `boundaries`, declare `@coqui/testing` and its aliases only in `devDependencies`. Use them only under the owning package's or workspace root's `test/` or `dev/`, or in files named `*.test.*` or `*.spec.*`. All other boundary rules still apply in those files.

Noche counts orange next actions in static JSX render trees, stylesheet selector groups and HTML. In HTML, the document is the default screen. Each `main`, `dialog` and element with `data-screen` defines a separate screen. Orange on a control and its styled descendants counts as one action. A second distinct orange control in that screen violates the rule. The tab bar's Map disc is exempt, including HTML elements with the `map-disc` or `noche-map-disc` class. Visual tests cover composed screens and runtime layout.

Boundaries, strictness, Noche, motion, pedagogy and release checks share the same executable inline HTML script scope. Each classic JavaScript or module script is parsed separately, with its own bindings and diagnostics on the original HTML lines. Boundaries also checks `<script type="module" src="...">` against the importing HTML file's package. In `apps/coqui/index.html`, Vite's `/src/` shorthand resolves from the app root.

The pure entry point is `runCheck(name, sources, lanes, directories)` in `checks.mjs`. Supply a map of workspace-relative POSIX paths to text, the parsed lane registry and, when relevant, the directory list. Fixtures run without loading the app or calling services.

The guardrails use the workspace root's pinned `typescript` devDependency. Adding a dependency to this package's manifest requires a lockfile change co-owned with `next-workspace`, outside this lane.
