## What I need

`coqui/tool/check_boundaries.dart` (a CODEOWNERS path) should learn the new `tools/lanes.json` keys so it matches `tools/lanes.py`:

1. `package_root_prefixes` (every prefix is a package root, not only `package_root_prefix`).
2. `workspaces` (Flutter `coqui/` and TypeScript `coqui-next/`, each with its `package_kind` and `package_roots`), including the rule that a lane's paths must be a package root of its own workspace.
3. `lockfile_rules` (`coqui-next/pnpm-lock.yaml` is owned only by lane `next-workspace`; the atomic dependency pair is `next-workspace` plus exactly one `ts_package` lane).
4. The `ts_package` kind when counting packages for multi-package stories (today only `package` counts).
5. The mixed Flutter and TypeScript check: no lane, branch or diff may span `coqui/` and `coqui-next/` (files under `shared_paths` are exempt).
6. "Ambiguous ownership": two primary lanes (no parents, kind not `multi_package`) may never overlap, even when they declare `conflicts_with`.

## Why

Story #1572 registers 31 `coqui-next/` lanes in `tools/lanes.json`. The Dart parser already accepts the file (it ignores the new keys and its overlap check passes), but it does not enforce the new rules, so the two guards could disagree.

## What I am using meanwhile

The Python guard (`.github/scripts/check_lanes.py`, run from `coqui-guardrails.yml`) enforces all of the rules above. The Dart side still only knows `coqui/packages/` and `package_root_prefix`.

## Order and branch

- Story #1572 (`lane/tool/1572`) lands the Python side and `tools/lanes.json`. A later `lane/tool/<n>` story, with Salim's OK because of CODEOWNERS, ports the Dart mirror.
