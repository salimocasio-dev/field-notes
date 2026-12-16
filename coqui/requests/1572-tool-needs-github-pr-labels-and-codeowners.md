## What I need

For the `github` lane (story #1573, M02, which owns `check_lanes.py`, `pr_guardrails.sh` and CODEOWNERS):

1. Pass the pull request's labels from the event payload into `.github/scripts/check_lanes.py`, and from there into `check_changed_files(..., labels=...)` in `tools/lanes.py`. The labels must come from the trusted event payload (not from the branch or PR text). Without them an atomic dependency branch (`lane/<pkg>+next-workspace/<n>`) cannot pass, because it requires the verified label `multi-package-ok`.
2. Add `/tools/lane_globs.py @salimocasio-dev` to `.github/CODEOWNERS`, with the matching test that covers the other `tools/lanes*` entries. The lane-matching code (pattern validation, matching and overlap detection) moved from `tools/lanes.py` to `tools/lane_globs.py` in story #1572, and the new file must keep the owner protection the old code had.

## Why

`check_changed_files` now fails closed: an atomic dependency branch that carries no verified `multi-package-ok` label is a violation, and `check_lanes.py` passes no labels today. Moving the matcher out of `tools/lanes.py` also dropped it from CODEOWNERS protection (Codex review of PR #1615, findings 3 and 9).

## What I am using meanwhile

Dependency pull requests fail closed: until the labels are wired, `check_lanes.py` rejects every atomic dependency branch. All other branches are checked as before. No `tools/lane_globs.py` protection exists until the CODEOWNERS line lands.

## Order and branch

- Story #1572 (`lane/tool/1572`) first, then story #1573 (`lane/github/1573`).
