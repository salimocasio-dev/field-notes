#!/usr/bin/env python3
"""Single-source-of-truth lane map loader, validator, and matcher for Coqui.

Reads `tools/lanes.json` and is shared by `tools/board.py` and
`.github/scripts/check_lanes.py` (invoked by `.github/scripts/pr_guardrails.sh`).
Pure Python 3 standard library only. Glob matching and overlap detection live in
`tools/lane_globs.py` and are re-exported here.

Two workspaces share the map: the Flutter app (`coqui/`, lanes of kind `package`)
and the TypeScript rewrite (`coqui-next/`, lanes of kind `ts_package` plus one
`ts_workspace` lane for root files). Rules on top of the path-overlap check:
- every package root prefix (`package_root_prefixes`) is blocked on unrestricted branches;
- one lane or branch may never span both workspaces;
- two primary lanes (no parents, not multi_package) may never overlap, even when they
  declare `conflicts_with` ("ambiguous ownership");
- a lockfile (`lockfile_rules`) is owned by exactly one lane; the only way to change it
  next to a package is an atomic dependency story pairing the owner with one package lane;
- `no_auto_merge` lanes are listed for the board and launcher.
"""

from __future__ import annotations

import json
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path
from typing import Iterable, Sequence

_LANES_DIR = str(Path(__file__).resolve().parent)
if _LANES_DIR not in sys.path:
    sys.path.insert(0, _LANES_DIR)

from lane_globs import (  # noqa: E402,F401
    _ParsedPattern,
    _concrete_segment,
    _match_segment,
    _next_seg_kind,
    _parse_pattern,
    _parsed_patterns_overlap,
    match_pattern,
    patterns_overlap,
    segment_overlap,
    validate_pattern,
)

_PLACEHOLDER_RE = re.compile(r"\{([A-Za-z0-9_]+)\}")
_LANE_ID_RE = re.compile(r"^[A-Za-z0-9._-]+$")
_DIGITS_RE = re.compile(r"^[0-9]+$")

# Lane kinds that count as one "package" when deciding whether a lane spans several.
PACKAGE_KINDS = ("package", "ts_package")
_WORKSPACE_LABELS = {"flutter": "Flutter", "next": "TypeScript"}


class LaneMapError(ValueError):
    """Raised when tools/lanes.json fails to load or validate."""


@dataclass(frozen=True)
class Lane:
    id: str
    kind: str
    paths: tuple[str, ...]
    generated_paths: tuple[str, ...] = ()
    parents: tuple[str, ...] = ()
    spans: tuple[str, ...] = ()
    conflicts_with: tuple[str, ...] = ()
    multi_package_ok: bool = False
    no_auto_merge: bool = False

    @property
    def owned_patterns(self) -> tuple[str, ...]:
        return (*self.paths, *self.generated_paths)


@dataclass(frozen=True)
class Workspace:
    name: str
    root: str
    package_kind: str
    package_roots: tuple[str, ...]
    unguarded_roots: tuple[str, ...] = ()


@dataclass(frozen=True)
class LockfileRule:
    name: str
    lockfile: str
    owner_lane: str
    workspace: str
    manifest_name: str
    requires_label: str


@dataclass(frozen=True)
class SanctionedMultiPackage:
    name: str
    combinations: tuple[tuple[str, ...], ...]
    extra_paths: tuple[str, ...] = ()
    branch_style: str = "lane"
    requires_label: str | None = None


@dataclass(frozen=True)
class BranchRules:
    lane_prefix: str
    story_prefix: str
    story_default_lane: str
    contracts_prefix: str = "contracts/"
    contracts_owner_lane: str = "coqui_contracts"
    contracts_required_lib_paths: tuple[str, ...] = (
        "coqui/packages/core/coqui_contracts/lib/**",
    )
    contracts_conformance_paths: tuple[str, ...] = (
        "coqui/packages/**",
        "coqui/app/**",
    )
    contracts_denied_paths: tuple[str, ...] = ()
    contracts_max_conformance_changed_lines: int = 6


@dataclass(frozen=True)
class ChangedFileStat:
    path: str
    status: str = "M"
    added_lines: int | None = None
    deleted_lines: int | None = None
    is_binary: bool = False


@dataclass(frozen=True)
class LaneMap:
    version: int
    shared_paths: tuple[str, ...]
    package_root_prefix: str
    multi_package_label: str
    branch_rules: BranchRules
    generated_path_groups: dict[str, tuple[str, ...]]
    sanctioned_multi_package: dict[str, SanctionedMultiPackage]
    lanes: dict[str, Lane]
    source_path: Path | None = None
    package_root_prefixes: tuple[str, ...] = ()
    workspaces: dict[str, Workspace] = field(default_factory=dict)
    lockfile_rules: dict[str, LockfileRule] = field(default_factory=dict)


@dataclass(frozen=True)
class BranchResolution:
    branch: str
    restricted: bool
    lane_ids: tuple[str, ...] = ()
    allowed_paths: tuple[str, ...] = ()
    generated_paths: tuple[str, ...] = ()
    shared_paths: tuple[str, ...] = ()
    owner_paths: tuple[str, ...] = ()
    required_lib_paths: tuple[str, ...] = ()
    denied_paths: tuple[str, ...] = ()
    conformance_max_changed_lines: int | None = None
    conformance_extensions: tuple[str, ...] = ()
    error: str | None = None
    required_changed_paths: tuple[str, ...] = ()
    required_label: str | None = None

    @property
    def all_allowed_patterns(self) -> tuple[str, ...]:
        return _dedupe((*self.allowed_paths, *self.generated_paths, *self.shared_paths))


def default_lane_map_path() -> Path:
    return Path(__file__).resolve().with_name("lanes.json")


def _dedupe(items: Iterable[str]) -> tuple[str, ...]:
    seen: set[str] = set()
    out: list[str] = []
    for item in items:
        if item not in seen:
            seen.add(item)
            out.append(item)
    return tuple(out)



# ---------------------------------------------------------------------------
# Loading and validation
# ---------------------------------------------------------------------------


def _expand_template_path(template_path: str, params: dict[str, str], lane_id: str, errors: list[str]) -> str:
    def repl(match: re.Match[str]) -> str:
        key = match.group(1)
        if key not in params:
            errors.append(f"lane {lane_id!r}: template path {template_path!r} references missing param {key!r}")
            return match.group(0)
        return params[key]

    return _PLACEHOLDER_RE.sub(repl, template_path)


def _as_str_list(obj: object, field: str, errors: list[str], *, allow_empty: bool = True) -> list[str]:
    if not isinstance(obj, list) or not all(isinstance(x, str) for x in obj):
        errors.append(f"{field} must be a list of strings")
        return []
    if not allow_empty and not obj:
        errors.append(f"{field} must be a non-empty list of strings")
    return list(obj)


def _parse_workspaces(raw: object, errors: list[str]) -> dict[str, Workspace]:
    out: dict[str, Workspace] = {}
    if not isinstance(raw, dict):
        errors.append("workspaces must be an object")
        return out
    for name, item in raw.items():
        if not isinstance(name, str) or not name:
            errors.append("workspaces keys must be non-empty strings")
            continue
        if not isinstance(item, dict):
            errors.append(f"workspaces.{name} must be an object")
            continue
        root, kind = item.get("root"), item.get("package_kind")
        if not isinstance(root, str) or not root.endswith("/") or root.startswith("/"):
            errors.append(f"workspaces.{name}.root must be a relative path ending with '/'")
            continue
        if not isinstance(kind, str) or not kind:
            errors.append(f"workspaces.{name}.package_kind must be a non-empty string")
            continue
        roots = tuple(_as_str_list(item.get("package_roots"), f"workspaces.{name}.package_roots", errors, allow_empty=False))
        unguarded = tuple(_as_str_list(item.get("unguarded_roots", []), f"workspaces.{name}.unguarded_roots", errors))
        out[name] = Workspace(name, root, kind, roots, unguarded)
    return out


def _parse_lockfile_rules(raw: object, errors: list[str]) -> dict[str, LockfileRule]:
    out: dict[str, LockfileRule] = {}
    if not isinstance(raw, dict):
        errors.append("lockfile_rules must be an object")
        return out
    for name, item in raw.items():
        if not isinstance(name, str) or not name:
            errors.append("lockfile_rules keys must be non-empty strings")
            continue
        if not isinstance(item, dict):
            errors.append(f"lockfile_rules.{name} must be an object")
            continue
        fields: dict[str, str] = {}
        for key in ("lockfile", "owner_lane", "workspace", "manifest_name", "requires_label"):
            val = item.get(key)
            if not isinstance(val, str) or not val:
                errors.append(f"lockfile_rules.{name}.{key} must be a non-empty string")
            else:
                fields[key] = val
        if len(fields) == 5:
            out[name] = LockfileRule(name=name, **fields)
    return out


def parse_lane_map(data: object, *, source_path: Path | None = None) -> tuple[LaneMap | None, list[str]]:
    errors: list[str] = []
    if not isinstance(data, dict):
        return None, ["lane map root must be a JSON object"]

    version = data.get("version")
    if version != 1 or isinstance(version, bool):
        errors.append(f"unsupported lane map version {version!r}; expected 1")

    shared_paths = tuple(_as_str_list(data.get("shared_paths", []), "shared_paths", errors))
    package_root_prefix = data.get("package_root_prefix")
    if not isinstance(package_root_prefix, str) or not package_root_prefix.endswith("/") or package_root_prefix.startswith("/"):
        errors.append("package_root_prefix must be a non-empty relative path ending with '/'")
        package_root_prefix = "coqui/packages/"

    multi_package_label = data.get("multi_package_label")
    if not isinstance(multi_package_label, str) or not multi_package_label:
        errors.append("multi_package_label must be a non-empty string")
        multi_package_label = "multi-package-ok"

    package_root_prefixes: tuple[str, ...] = (package_root_prefix,)
    raw_prefixes = data.get("package_root_prefixes")
    if raw_prefixes is not None:
        package_root_prefixes = tuple(
            _as_str_list(raw_prefixes, "package_root_prefixes", errors, allow_empty=False)
        )
    workspaces = _parse_workspaces(data.get("workspaces", {}), errors)
    lockfile_rules = _parse_lockfile_rules(data.get("lockfile_rules", {}), errors)

    raw_branch_rules = data.get("branch_rules")
    if not isinstance(raw_branch_rules, dict):
        errors.append("branch_rules must be an object")
        branch_rules = BranchRules("lane/", "story/", "scene_port")
    else:
        lane_prefix = raw_branch_rules.get("lane_prefix")
        story_prefix = raw_branch_rules.get("story_prefix")
        story_default_lane = raw_branch_rules.get("story_default_lane")
        contracts_prefix = raw_branch_rules.get("contracts_prefix")
        contracts_owner_lane = raw_branch_rules.get("contracts_owner_lane")
        raw_contracts_required_lib = raw_branch_rules.get("contracts_required_lib_paths")
        raw_contracts_conformance = raw_branch_rules.get("contracts_conformance_paths")
        raw_contracts_denied = raw_branch_rules.get("contracts_denied_paths", [])
        raw_max_conformance_lines = raw_branch_rules.get("contracts_max_conformance_changed_lines")
        if not isinstance(lane_prefix, str) or not lane_prefix.endswith("/"):
            errors.append("branch_rules.lane_prefix must be a string ending with '/'")
            lane_prefix = "lane/"
        if not isinstance(story_prefix, str) or not story_prefix.endswith("/"):
            errors.append("branch_rules.story_prefix must be a string ending with '/'")
            story_prefix = "story/"
        if not isinstance(story_default_lane, str) or not story_default_lane:
            errors.append("branch_rules.story_default_lane must be a non-empty string")
            story_default_lane = ""
        if not isinstance(contracts_prefix, str) or not contracts_prefix.endswith("/"):
            errors.append("branch_rules.contracts_prefix must be a string ending with '/'")
            contracts_prefix = "contracts/"
        if not isinstance(contracts_owner_lane, str) or not contracts_owner_lane:
            errors.append("branch_rules.contracts_owner_lane must be a non-empty string")
            contracts_owner_lane = ""
        contracts_required_lib_paths = tuple(
            _as_str_list(
                raw_contracts_required_lib,
                "branch_rules.contracts_required_lib_paths",
                errors,
                allow_empty=False,
            )
        )
        contracts_conformance_paths = tuple(
            _as_str_list(
                raw_contracts_conformance,
                "branch_rules.contracts_conformance_paths",
                errors,
                allow_empty=False,
            )
        )
        contracts_denied_paths = tuple(
            _as_str_list(
                raw_contracts_denied,
                "branch_rules.contracts_denied_paths",
                errors,
                allow_empty=True,
            )
        )
        if (
            isinstance(raw_max_conformance_lines, bool)
            or not isinstance(raw_max_conformance_lines, int)
            or raw_max_conformance_lines <= 0
        ):
            errors.append(
                "branch_rules.contracts_max_conformance_changed_lines must be a positive integer"
            )
            contracts_max_conformance_changed_lines = 6
        else:
            contracts_max_conformance_changed_lines = raw_max_conformance_lines
        branch_rules = BranchRules(
            lane_prefix,
            story_prefix,
            story_default_lane,
            contracts_prefix,
            contracts_owner_lane,
            contracts_required_lib_paths,
            contracts_conformance_paths,
            contracts_denied_paths,
            contracts_max_conformance_changed_lines,
        )

    raw_gen_groups = data.get("generated_path_groups", {})
    generated_path_groups: dict[str, tuple[str, ...]] = {}
    if not isinstance(raw_gen_groups, dict):
        errors.append("generated_path_groups must be an object")
    else:
        for group_name, group_paths in raw_gen_groups.items():
            if not isinstance(group_name, str) or not group_name:
                errors.append("generated_path_groups keys must be non-empty strings")
                continue
            generated_path_groups[group_name] = tuple(
                _as_str_list(group_paths, f"generated_path_groups.{group_name}", errors, allow_empty=False)
            )

    raw_templates = data.get("templates", {})
    if not isinstance(raw_templates, dict):
        errors.append("templates must be an object")
        raw_templates = {}

    raw_lanes = data.get("lanes")
    lanes: dict[str, Lane] = {}
    if not isinstance(raw_lanes, dict) or not raw_lanes:
        errors.append("lanes must be a non-empty object")
    else:
        for lane_id, raw_lane in raw_lanes.items():
            if not isinstance(lane_id, str) or not _LANE_ID_RE.match(lane_id):
                errors.append(f"invalid lane id {lane_id!r} (allowed: letters, digits, '.', '_', '-')")
                continue
            if not isinstance(raw_lane, dict):
                errors.append(f"lane {lane_id!r} must be an object")
                continue

            tmpl_name = raw_lane.get("template")
            tmpl: dict[str, object] = {}
            params: dict[str, str] = {}
            if tmpl_name is not None:
                if not isinstance(tmpl_name, str) or tmpl_name not in raw_templates:
                    errors.append(f"lane {lane_id!r}: unknown template {tmpl_name!r}")
                elif not isinstance(raw_templates[tmpl_name], dict):
                    errors.append(f"template {tmpl_name!r} must be an object")
                else:
                    tmpl = raw_templates[tmpl_name]
                raw_params = raw_lane.get("params", {})
                if not isinstance(raw_params, dict):
                    errors.append(f"lane {lane_id!r}.params must be an object")
                else:
                    for pk, pv in raw_params.items():
                        if not isinstance(pk, str) or not isinstance(pv, str) or not pv or "/" in pv or "\\" in pv:
                            errors.append(f"lane {lane_id!r}.params[{pk!r}] must be a non-empty single-segment string")
                        else:
                            params[pk] = pv

            kind = raw_lane.get("kind", tmpl.get("kind"))
            if not isinstance(kind, str) or not kind:
                errors.append(f"lane {lane_id!r}.kind must be a non-empty string")
                kind = ""

            raw_parents = raw_lane.get("parents", tmpl.get("parents", []))
            parents = tuple(_as_str_list(raw_parents, f"lanes.{lane_id}.parents", errors))

            raw_spans = raw_lane.get("spans", tmpl.get("spans", []))
            spans = tuple(_as_str_list(raw_spans, f"lanes.{lane_id}.spans", errors))

            raw_conflicts = raw_lane.get("conflicts_with", tmpl.get("conflicts_with", []))
            conflicts_with = tuple(_as_str_list(raw_conflicts, f"lanes.{lane_id}.conflicts_with", errors))

            multi_ok = raw_lane.get("multi_package_ok", tmpl.get("multi_package_ok", False))
            if not isinstance(multi_ok, bool):
                errors.append(f"lanes.{lane_id}.multi_package_ok must be a boolean")
                multi_ok = False

            no_auto_merge = raw_lane.get("no_auto_merge", tmpl.get("no_auto_merge", False))
            if not isinstance(no_auto_merge, bool):
                errors.append(f"lanes.{lane_id}.no_auto_merge must be a boolean")
                no_auto_merge = False

            gen_group = raw_lane.get("generated_group", tmpl.get("generated_group"))
            generated_paths: tuple[str, ...] = ()
            if gen_group is not None:
                if not isinstance(gen_group, str) or gen_group not in generated_path_groups:
                    errors.append(f"lanes.{lane_id}.generated_group references unknown group {gen_group!r}")
                else:
                    generated_paths = generated_path_groups[gen_group]

            raw_paths = raw_lane.get("paths")
            if raw_paths is None:
                tmpl_paths = _as_str_list(tmpl.get("paths", []), f"templates.{tmpl_name}.paths", errors, allow_empty=False)
                expanded_paths = [_expand_template_path(p, params, lane_id, errors) for p in tmpl_paths]
            else:
                expanded_paths = _as_str_list(raw_paths, f"lanes.{lane_id}.paths", errors, allow_empty=False)

            lanes[lane_id] = Lane(
                id=lane_id,
                kind=kind,
                paths=tuple(expanded_paths),
                generated_paths=generated_paths,
                parents=parents,
                spans=spans,
                conflicts_with=conflicts_with,
                multi_package_ok=multi_ok,
                no_auto_merge=no_auto_merge,
            )

    raw_sanctioned = data.get("sanctioned_multi_package", {})
    sanctioned_multi_package: dict[str, SanctionedMultiPackage] = {}
    if not isinstance(raw_sanctioned, dict):
        errors.append("sanctioned_multi_package must be an object")
    else:
        for rule_name, raw_rule in raw_sanctioned.items():
            if not isinstance(rule_name, str) or not rule_name:
                errors.append("sanctioned_multi_package keys must be non-empty strings")
                continue
            if not isinstance(raw_rule, dict):
                errors.append(f"sanctioned_multi_package.{rule_name} must be an object")
                continue
            raw_combos = raw_rule.get("combinations")
            combos: list[tuple[str, ...]] = []
            if not isinstance(raw_combos, list) or not raw_combos:
                errors.append(f"sanctioned_multi_package.{rule_name}.combinations must be a non-empty list")
            else:
                for idx, combo in enumerate(raw_combos):
                    combo_list = _as_str_list(
                        combo,
                        f"sanctioned_multi_package.{rule_name}.combinations[{idx}]",
                        errors,
                        allow_empty=False,
                    )
                    if combo_list:
                        combos.append(tuple(sorted(combo_list)))
            extra_paths = tuple(_as_str_list(raw_rule.get("extra_paths", []), f"sanctioned_multi_package.{rule_name}.extra_paths", errors))
            branch_style = raw_rule.get("branch_style", "lane")
            if branch_style not in ("lane", "story"):
                errors.append(f"sanctioned_multi_package.{rule_name}.branch_style must be 'lane' or 'story', got {branch_style!r}")
                branch_style = "lane"
            req_label = raw_rule.get("requires_label")
            if req_label is not None and (not isinstance(req_label, str) or not req_label):
                errors.append(f"sanctioned_multi_package.{rule_name}.requires_label must be null or a non-empty string")
                req_label = None
            sanctioned_multi_package[rule_name] = SanctionedMultiPackage(
                name=rule_name,
                combinations=tuple(combos),
                extra_paths=extra_paths,
                branch_style=branch_style,
                requires_label=req_label,
            )

    lane_map = LaneMap(
        version=version if isinstance(version, int) else 0,
        shared_paths=shared_paths,
        package_root_prefix=package_root_prefix,
        multi_package_label=multi_package_label,
        branch_rules=branch_rules,
        generated_path_groups=generated_path_groups,
        sanctioned_multi_package=sanctioned_multi_package,
        lanes=lanes,
        source_path=source_path,
        package_root_prefixes=package_root_prefixes,
        workspaces=workspaces,
        lockfile_rules=lockfile_rules,
    )
    return lane_map, errors


def ancestors_of(lane_map: LaneMap, lane_id: str) -> set[str]:
    """Return transitive parents of `lane_id` (excluding `lane_id` itself)."""
    result: set[str] = set()
    stack = list(lane_map.lanes[lane_id].parents) if lane_id in lane_map.lanes else []
    while stack:
        cur = stack.pop()
        if cur == lane_id or cur in result:
            continue
        result.add(cur)
        if cur in lane_map.lanes:
            stack.extend(lane_map.lanes[cur].parents)
    return result


def are_declared_exclusive(lane_map: LaneMap, lane_a: str, lane_b: str) -> bool:
    """True if lane_a and lane_b are declared mutually exclusive in the lane graph."""
    if lane_a == lane_b:
        return True
    a = lane_map.lanes[lane_a]
    b = lane_map.lanes[lane_b]
    anc_a = ancestors_of(lane_map, lane_a)
    anc_b = ancestors_of(lane_map, lane_b)
    if lane_a in anc_b or lane_b in anc_a:
        return True
    spans_a = set(a.spans)
    spans_b = set(b.spans)
    if lane_b in spans_a or bool(spans_a & anc_b):
        return True
    if lane_a in spans_b or bool(spans_b & anc_a):
        return True
    if lane_b in a.conflicts_with or lane_a in b.conflicts_with:
        return True
    return False


def validate_lane_map(lane_map: LaneMap) -> list[str]:
    """Validate references, pattern syntax, parent acyclicity, and concurrent-lane non-overlap."""
    errors: list[str] = []
    invalid_patterns: set[str] = set()

    def check_pat(pat: str, where: str) -> None:
        err = validate_pattern(pat)
        if err is not None:
            errors.append(f"{where}: {err}")
            invalid_patterns.add(pat)

    for p in lane_map.shared_paths:
        check_pat(p, "shared_paths")

    for gname, gpaths in lane_map.generated_path_groups.items():
        for p in gpaths:
            check_pat(p, f"generated_path_groups.{gname}")

    if lane_map.branch_rules.story_default_lane not in lane_map.lanes:
        errors.append(
            f"branch_rules.story_default_lane references unknown lane {lane_map.branch_rules.story_default_lane!r}"
        )

    if lane_map.branch_rules.contracts_owner_lane not in lane_map.lanes:
        errors.append(
            f"branch_rules.contracts_owner_lane references unknown lane {lane_map.branch_rules.contracts_owner_lane!r}"
        )
    for p in lane_map.branch_rules.contracts_required_lib_paths:
        check_pat(p, "branch_rules.contracts_required_lib_paths")
    for p in lane_map.branch_rules.contracts_conformance_paths:
        check_pat(p, "branch_rules.contracts_conformance_paths")
    for p in lane_map.branch_rules.contracts_denied_paths:
        check_pat(p, "branch_rules.contracts_denied_paths")
    max_lines = lane_map.branch_rules.contracts_max_conformance_changed_lines
    if isinstance(max_lines, bool) or not isinstance(max_lines, int) or max_lines <= 0:
        errors.append(
            "branch_rules.contracts_max_conformance_changed_lines must be a positive integer"
        )

    for rule_name, rule in lane_map.sanctioned_multi_package.items():
        for combo in rule.combinations:
            for lid in combo:
                if lid not in lane_map.lanes:
                    errors.append(f"sanctioned_multi_package.{rule_name} references unknown lane {lid!r}")
        for p in rule.extra_paths:
            check_pat(p, f"sanctioned_multi_package.{rule_name}.extra_paths")

    for lane_id, lane in lane_map.lanes.items():
        if not lane.paths:
            errors.append(f"lanes.{lane_id}.paths must be non-empty")
        for p in lane.paths:
            check_pat(p, f"lanes.{lane_id}.paths")
        for parent in lane.parents:
            if parent == lane_id:
                errors.append(f"lanes.{lane_id}.parents cannot reference itself")
            elif parent not in lane_map.lanes:
                errors.append(f"lanes.{lane_id}.parents references unknown lane {parent!r}")
        for span in lane.spans:
            if span == lane_id:
                errors.append(f"lanes.{lane_id}.spans cannot reference itself")
            elif span not in lane_map.lanes:
                errors.append(f"lanes.{lane_id}.spans references unknown lane {span!r}")
        for other in lane.conflicts_with:
            if other == lane_id:
                errors.append(f"lanes.{lane_id}.conflicts_with cannot reference itself")
            elif other not in lane_map.lanes:
                errors.append(f"lanes.{lane_id}.conflicts_with references unknown lane {other!r}")

    # Detect parent cycles via 3-color DFS.
    color: dict[str, int] = {}  # 0=unvisited, 1=visiting, 2=done

    def dfs_cycle(lid: str, trail: list[str]) -> None:
        color[lid] = 1
        for parent in lane_map.lanes[lid].parents:
            if parent not in lane_map.lanes:
                continue
            state = color.get(parent, 0)
            if state == 1:
                cycle = " -> ".join(trail[trail.index(parent) :] + [parent])
                errors.append(f"parent cycle detected: {cycle}")
            elif state == 0:
                dfs_cycle(parent, trail + [parent])
        color[lid] = 2

    for lane_id in lane_map.lanes:
        if color.get(lane_id, 0) == 0:
            dfs_cycle(lane_id, [lane_id])

    # Pairwise overlap check across all distinct lanes not declared mutually exclusive.
    lane_ids = list(lane_map.lanes.keys())
    ancestors_cache = {lid: ancestors_of(lane_map, lid) for lid in lane_ids}

    def declared_excl(lid_a: str, lid_b: str) -> bool:
        a = lane_map.lanes[lid_a]
        b = lane_map.lanes[lid_b]
        anc_a = ancestors_cache[lid_a]
        anc_b = ancestors_cache[lid_b]
        if lid_a in anc_b or lid_b in anc_a:
            return True
        if lid_b in a.spans or any(s in anc_b for s in a.spans):
            return True
        if lid_a in b.spans or any(s in anc_a for s in b.spans):
            return True
        if lid_b in a.conflicts_with or lid_a in b.conflicts_with:
            return True
        return False

    parsed_by_lane = {
        lid: [_parse_pattern(p) for p in lane_map.lanes[lid].paths if p not in invalid_patterns]
        for lid in lane_ids
    }

    for i in range(len(lane_ids)):
        lid_a = lane_ids[i]
        valid_a = parsed_by_lane[lid_a]
        for j in range(i + 1, len(lane_ids)):
            lid_b = lane_ids[j]
            if declared_excl(lid_a, lid_b):
                continue
            valid_b = parsed_by_lane[lid_b]
            found_overlap = False
            for pa in valid_a:
                for pb in valid_b:
                    witness = _parsed_patterns_overlap(pa, pb)
                    if witness is not None:
                        errors.append(
                            f"overlapping concurrent lanes {lid_a!r} and {lid_b!r}: "
                            f"patterns {pa.raw!r} and {pb.raw!r} both match {witness!r}"
                        )
                        found_overlap = True
                        break
                if found_overlap:
                    break

    # Primary lanes own paths outright: no overlap, even when they declare conflicts_with
    # (undeclared overlaps were reported above).
    primary = [lid for lid in lane_ids if _is_primary(lane_map.lanes[lid])]
    for i, lid_a in enumerate(primary):
        for lid_b in primary[i + 1 :]:
            if not declared_excl(lid_a, lid_b):
                continue  # already reported above as "overlapping concurrent lanes"
            for pa in parsed_by_lane[lid_a]:
                witness = next(
                    (w for pb in parsed_by_lane[lid_b] if (w := _parsed_patterns_overlap(pa, pb)) is not None),
                    None,
                )
                if witness is not None:
                    errors.append(
                        f"ambiguous ownership: primary lanes {lid_a!r} and {lid_b!r} both own {witness!r} "
                        "(conflicts_with does not make shared ownership legal)"
                    )
                    break

    generated_by_lane = [
        (lid, [_parse_pattern(p) for p in lane.generated_paths if validate_pattern(p) is None])
        for lid, lane in lane_map.lanes.items()
        if lane.generated_paths
    ]
    # Generated outputs must have a single owner, even for related or exclusive lanes.
    for i, (lid_a, paths_a) in enumerate(generated_by_lane):
        for lid_b, paths_b in generated_by_lane[i + 1 :]:
            overlap = next(
                ((pa.raw, pb.raw, witness) for pa in paths_a for pb in paths_b
                 if (witness := _parsed_patterns_overlap(pa, pb)) is not None),
                None,
            )
            if overlap is not None:
                pa, pb, witness = overlap
                errors.append(
                    f"overlapping generated_paths of lanes {lid_a!r} and {lid_b!r}: "
                    f"patterns {pa!r} and {pb!r} both match {witness!r}"
                )

    for lid, lane in lane_map.lanes.items():
        for gp in lane.generated_paths:
            if validate_pattern(gp) is not None:
                continue
            for other_id, other in lane_map.lanes.items():
                if other_id == lid or other_id in ancestors_cache[lid] or lid in ancestors_cache[other_id]:
                    continue
                for op in other.paths:
                    witness = patterns_overlap(gp, op) if validate_pattern(op) is None else None
                    if witness is not None:
                        errors.append(
                            f"generated_paths {gp!r} of lane {lid!r} overlap lane {other_id!r} path {op!r} "
                            f"(both match {witness!r})"
                        )
                        break

    errors.extend(_validate_workspaces(lane_map))
    return errors


def _is_primary(lane: Lane) -> bool:
    return not lane.parents and lane.kind != "multi_package"


def _validate_workspaces(lane_map: LaneMap) -> list[str]:
    """Check package_root_prefixes, workspaces, lane/workspace fit and lockfile ownership."""
    errors: list[str] = []
    wss = lane_map.workspaces
    prefixes = lane_map.package_root_prefixes or (lane_map.package_root_prefix,)

    seen_prefixes: set[str] = set()
    for pre in prefixes:
        if not pre or pre.startswith("/") or not pre.endswith("/"):
            errors.append(f"package_root_prefixes entry {pre!r} must be a non-empty relative path ending with '/'")
        if pre in seen_prefixes:
            errors.append(f"package_root_prefixes lists {pre!r} twice")
        seen_prefixes.add(pre)
        if wss and not any(pre.startswith(ws.root) for ws in wss.values()):
            errors.append(f"package_root_prefixes entry {pre!r} is not inside any workspace root")
    if lane_map.package_root_prefix not in prefixes:
        errors.append(f"package_root_prefixes must contain package_root_prefix {lane_map.package_root_prefix!r}")

    kinds: dict[str, str] = {}
    shared_patterns = [p for p in lane_map.shared_paths if validate_pattern(p) is None]
    for ws in wss.values():
        for other in wss.values():
            if other.name != ws.name and other.root.startswith(ws.root):
                errors.append(f"workspace roots overlap: {ws.root!r} ({ws.name}) is a prefix of {other.root!r} ({other.name})")
        if ws.package_kind in kinds:
            errors.append(f"workspaces {kinds[ws.package_kind]!r} and {ws.name!r} share package_kind {ws.package_kind!r}")
        kinds[ws.package_kind] = ws.name
        if ws.package_kind == "ts_package":
            pnpm = lane_map.lockfile_rules.get("pnpm")
            if pnpm is None:
                errors.append(f"workspace {ws.name!r} requires lockfile_rules.pnpm")
            else:
                if pnpm.workspace != ws.name:
                    errors.append(f"lockfile_rules.pnpm.workspace must be {ws.name!r}")
                lockfile = ws.root + "pnpm-lock.yaml"
                if pnpm.lockfile != lockfile:
                    errors.append(f"lockfile_rules.pnpm.lockfile must be {lockfile!r}")
                if pnpm.manifest_name != "package.json":
                    errors.append("lockfile_rules.pnpm.manifest_name must be 'package.json'")
        for pat in ws.package_roots:
            err = validate_pattern(pat)
            if err is not None:
                errors.append(f"workspaces.{ws.name}.package_roots {pat!r}: {err}")
            elif "**" in pat:
                errors.append(f"workspaces.{ws.name}.package_roots {pat!r} must not contain '**'")
            if not pat.startswith(ws.root):
                errors.append(f"workspaces.{ws.name}.package_roots {pat!r} must start with root {ws.root!r}")
            if pat not in ws.unguarded_roots and not any(pat.startswith(pre) for pre in prefixes):
                errors.append(
                    f"workspaces.{ws.name}.package_roots {pat!r} is not covered by any package_root_prefixes "
                    "entry (add the prefix or list the root in unguarded_roots)"
                )
            if err is None and "**" not in pat:
                for shared in shared_patterns:
                    witness = patterns_overlap(shared, pat + "/**")
                    if witness is not None:
                        errors.append(
                            f"shared_paths {shared!r} overlaps package root {pat!r} of workspace {ws.name!r} "
                            f"(both match {witness!r})"
                        )
        for ug in ws.unguarded_roots:
            if ug not in ws.package_roots:
                errors.append(f"workspaces.{ws.name}.unguarded_roots {ug!r} is not in package_roots")

    for lane in lane_map.lanes.values():
        if lane.kind == "ts_package":
            if len(lane.paths) != 1:
                errors.append(f"lane {lane.id!r} of kind 'ts_package' must have exactly one path")
            elif not lane.paths[0].endswith("/**") or "*" in lane.paths[0][:-3]:
                errors.append(
                    f"lane {lane.id!r} path {lane.paths[0]!r} must be a concrete package directory ending in '/**'"
                )
        for ws in wss.values():
            if lane.kind != ws.package_kind:
                continue
            for path in lane.paths:
                if not path.endswith("/**") or not any(match_pattern(r, path[:-3]) for r in ws.package_roots):
                    errors.append(f"lane {lane.id!r} path {path!r} is not a package root of workspace {ws.name!r}")
        spanned = sorted(lane_workspaces(lane_map, lane.id))
        if len(spanned) > 1:
            errors.append(f"lane {lane.id!r} {_mixed_text(lane_map, spanned)} workspaces")

    for rule in lane_map.lockfile_rules.values():
        where = f"lockfile_rules.{rule.name}"
        if rule.owner_lane not in lane_map.lanes:
            errors.append(f"{where}.owner_lane references unknown lane {rule.owner_lane!r}")
        if rule.workspace not in wss:
            errors.append(f"{where}.workspace references unknown workspace {rule.workspace!r}")
        if rule.manifest_name in (".", "..") or "/" in rule.manifest_name or "*" in rule.manifest_name:
            errors.append(f"{where}.manifest_name {rule.manifest_name!r} must be a literal file name")
        err = validate_pattern(rule.lockfile)
        if err is not None or "*" in rule.lockfile:
            errors.append(f"{where}.lockfile {rule.lockfile!r} must be a literal file path")
            continue
        if rule.owner_lane in lane_map.lanes:
            lf = rule.lockfile
            holders = [lid for lid, ln in lane_map.lanes.items() if any(match_pattern(p, lf) for p in ln.paths)]
            extra = [f"lane {lid} generated_paths" for lid, ln in lane_map.lanes.items()
                     if any(match_pattern(p, lf) for p in ln.generated_paths)]
            if any(match_pattern(p, lf) for p in lane_map.shared_paths):
                extra.append("shared_paths")
            if any(match_pattern(p, lf) for r in lane_map.sanctioned_multi_package.values() for p in r.extra_paths):
                extra.append("sanctioned extra_paths")
            if any(match_pattern(p, lf) for p in lane_map.branch_rules.contracts_conformance_paths):
                extra.append("contracts_conformance_paths")
            if holders != [rule.owner_lane] or extra:
                errors.append(
                    f"lockfile {lf!r} must be exclusively owned by lane {rule.owner_lane!r} "
                    f"(matched by: {', '.join(holders + extra) or 'no lane'})"
                )
    return errors


def lane_workspaces(lane_map: LaneMap, lane_id: str) -> set[str]:
    """Names of the workspaces whose root any path of `lane_id` can reach."""
    lane = lane_map.lanes[lane_id]
    return {
        ws.name
        for ws in lane_map.workspaces.values()
        if any(patterns_overlap(p, ws.root + "**") is not None for p in lane.paths)
    }


def _mixed_text(lane_map: LaneMap, names: Iterable[str]) -> str:
    parts = [
        f"{_WORKSPACE_LABELS.get(n, n)} ({lane_map.workspaces[n].root})" for n in sorted(names)
    ]
    return "mixes " + " and ".join(parts)


def no_auto_merge_lanes(lane_map: LaneMap) -> frozenset[str]:
    """Lane IDs whose stories never auto-merge (they wait for Salim)."""
    return frozenset(lid for lid, lane in lane_map.lanes.items() if lane.no_auto_merge)


def owners_of(lane_map: LaneMap, path: str) -> list[str]:
    """Primary lanes whose source or generated patterns match `path`."""
    return [
        lid
        for lid, lane in lane_map.lanes.items()
        if _is_primary(lane) and any(match_pattern(p, path) for p in lane.owned_patterns)
    ]


def resolve_owner(lane_map: LaneMap, path: str) -> tuple[str | None, str | None]:
    """Return `(owner_lane, error)` for `path`."""
    owners = owners_of(lane_map, path)
    if len(owners) > 1:
        return None, f"ambiguous ownership: '{path}' is owned by lanes {', '.join(sorted(owners))}"
    if owners:
        return owners[0], None
    prefixes = lane_map.package_root_prefixes or (lane_map.package_root_prefix,)
    if any(path.startswith(pre) for pre in prefixes):
        return None, f"unowned package path: '{path}' is under a package root but no lane owns it"
    return None, None


def load_lane_map(path: str | Path | None = None, *, validate: bool = True) -> LaneMap:
    """Load `tools/lanes.json` (or custom path), optionally validating schema & overlaps."""
    file_path = Path(path) if path is not None else default_lane_map_path()
    if not file_path.is_file():
        raise LaneMapError(f"missing lane map file: {file_path}")
    try:
        raw = json.loads(file_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        raise LaneMapError(f"invalid JSON in {file_path}: {exc}") from exc

    lane_map, parse_errors = parse_lane_map(raw, source_path=file_path)
    all_errors = list(parse_errors)
    if lane_map is not None and validate:
        all_errors.extend(validate_lane_map(lane_map))
    if all_errors:
        joined = "\n  - ".join(all_errors)
        raise LaneMapError(f"invalid lane map {file_path}:\n  - {joined}")
    assert lane_map is not None
    return lane_map


# ---------------------------------------------------------------------------
# Conflict detection, multi-package sanctioning, and branch resolution
# ---------------------------------------------------------------------------


def lanes_conflict(lane_map: LaneMap, lane_a: str, lane_b: str) -> bool:
    """True if lane_a and lane_b cannot be held concurrently."""
    if lane_a == lane_b:
        return True
    if lane_a not in lane_map.lanes or lane_b not in lane_map.lanes:
        return False
    if are_declared_exclusive(lane_map, lane_a, lane_b):
        return True
    for pa in lane_map.lanes[lane_a].owned_patterns:
        for pb in lane_map.lanes[lane_b].owned_patterns:
            if patterns_overlap(pa, pb) is not None:
                return True
    return False


def any_lanes_conflict(
    lane_map: LaneMap, lanes_a: Iterable[str], lanes_b: Iterable[str]
) -> tuple[str, str] | None:
    """Return the first conflicting (lane_a, lane_b) pair, or None if concurrent."""
    list_b = list(lanes_b)
    for la in lanes_a:
        for lb in list_b:
            if lanes_conflict(lane_map, la, lb):
                return (la, lb)
    return None


def touched_packages(lane_map: LaneMap, lane_id: str) -> set[str]:
    """Return all package lane IDs (kind in PACKAGE_KINDS) whose paths overlap `lane_id.paths`."""
    if lane_id not in lane_map.lanes:
        return set()
    lane = lane_map.lanes[lane_id]
    pkgs: set[str] = set()
    for pkg_id, pkg_lane in lane_map.lanes.items():
        if pkg_lane.kind not in PACKAGE_KINDS:
            continue
        if any(patterns_overlap(p1, p2) is not None for p1 in lane.paths for p2 in pkg_lane.paths):
            pkgs.add(pkg_id)
    return pkgs


def find_sanctioned_multi_package(
    lane_map: LaneMap, lane_ids: Iterable[str]
) -> SanctionedMultiPackage | None:
    target = tuple(sorted(lane_ids))
    for rule in lane_map.sanctioned_multi_package.values():
        if target in rule.combinations:
            return rule
    return None


def _mixed_lanes_text(lane_map: LaneMap, lane_ids: Sequence[str]) -> str | None:
    spanned: set[str] = set()
    for lid in lane_ids:
        spanned |= lane_workspaces(lane_map, lid)
    return _mixed_text(lane_map, spanned) if len(spanned) > 1 else None


def _lockfile_pairing(
    lane_map: LaneMap, lane_ids: Sequence[str]
) -> tuple[LockfileRule, str | None, str | None] | None:
    """Lockfile-owner handling for a multi-lane set: `(rule, package_lane, error)` or None."""
    if len(lane_ids) < 2:
        return None
    for rule in lane_map.lockfile_rules.values():
        if rule.owner_lane not in lane_ids:
            continue
        ws = lane_map.workspaces.get(rule.workspace)
        others = [lid for lid in lane_ids if lid != rule.owner_lane]
        if len(others) == 1 and ws is not None and lane_map.lanes[others[0]].kind == ws.package_kind:
            return rule, others[0], None
        return rule, None, (
            f"atomic dependency story pairs the lockfile owner {rule.owner_lane!r} ({rule.lockfile}) "
            "with exactly one package lane"
        )
    return None


def validate_issue_lanes(
    lane_map: LaneMap,
    lane_ids: Sequence[str],
    issue_labels: Iterable[str],
) -> str | None:
    """Validate an issue's lane IDs and required multi-package labels. Returns error or None."""
    if not lane_ids:
        return "story has no lane label"
    if len(set(lane_ids)) != len(lane_ids):
        return f"story has duplicate lane labels: {list(lane_ids)}"
    unknown = [lid for lid in lane_ids if lid not in lane_map.lanes]
    if unknown:
        return f"unknown lane(s) {', '.join(repr(u) for u in unknown)} (not in tools/lanes.json)"

    mixed = _mixed_lanes_text(lane_map, lane_ids)
    if mixed is not None:
        return f"lanes {'+'.join(sorted(lane_ids))} {mixed} workspaces"
    pairing = _lockfile_pairing(lane_map, lane_ids)
    if pairing is not None:
        rule, _pkg_lane, pair_err = pairing
        if pair_err is not None:
            return pair_err
        if rule.requires_label not in set(issue_labels):
            return (
                f"atomic dependency story {'+'.join(sorted(lane_ids))} "
                f"({rule.lockfile}) requires label {rule.requires_label!r}"
            )
        return None

    all_pkgs: set[str] = set()
    for lid in lane_ids:
        all_pkgs.update(touched_packages(lane_map, lid))

    if len(lane_ids) == 1:
        lane = lane_map.lanes[lane_ids[0]]
        if len(all_pkgs) > 1 and not lane.multi_package_ok:
            return (
                f"lane {lane.id!r} touches multiple packages ({', '.join(sorted(all_pkgs))}) "
                "and is not marked multi_package_ok"
            )
        return None

    if len(all_pkgs) <= 1:
        return None

    sanctioned = find_sanctioned_multi_package(lane_map, lane_ids)
    if sanctioned is None:
        return (
            f"lanes {'+'.join(sorted(lane_ids))} touch multiple packages "
            f"({', '.join(sorted(all_pkgs))}) and are not a sanctioned multi-package combination"
        )
    label_set = set(issue_labels)
    if sanctioned.requires_label and sanctioned.requires_label not in label_set:
        return (
            f"multi-package combination {'+'.join(sorted(lane_ids))} "
            f"({sanctioned.name}) requires label {sanctioned.requires_label!r}"
        )
    return None


def branch_for_lanes(lane_map: LaneMap, issue_number: int, lane_ids: Sequence[str]) -> str:
    """Compute the canonical git branch name for an issue's lane IDs."""
    if not lane_ids:
        raise ValueError("lane_ids must be non-empty")
    if len(lane_ids) == 1:
        return f"{lane_map.branch_rules.lane_prefix}{lane_ids[0]}/{issue_number}"
    sanctioned = find_sanctioned_multi_package(lane_map, lane_ids)
    if sanctioned is not None and sanctioned.branch_style == "story":
        return f"{lane_map.branch_rules.story_prefix}{issue_number}"
    joined = "+".join(sorted(lane_ids))
    return f"{lane_map.branch_rules.lane_prefix}{joined}/{issue_number}"


def resolve_branch(lane_map: LaneMap, branch: str) -> BranchResolution:
    """Resolve a git branch name against the lane map."""
    lane_prefix = lane_map.branch_rules.lane_prefix
    story_prefix = lane_map.branch_rules.story_prefix
    contracts_prefix = lane_map.branch_rules.contracts_prefix

    if branch.startswith(lane_prefix):
        after = branch[len(lane_prefix) :]
        if "/" not in after:
            return BranchResolution(
                branch=branch,
                restricted=True,
                error=f"branch '{branch}' must match '{lane_prefix}<lane>/<id>'",
            )
        spec, rest = after.split("/", 1)
        if not spec or not rest:
            return BranchResolution(
                branch=branch,
                restricted=True,
                error=f"branch '{branch}' must match '{lane_prefix}<lane>/<id>'",
            )
        parts = spec.split("+")
        if any(not p for p in parts):
            return BranchResolution(
                branch=branch,
                restricted=True,
                error=f"branch '{branch}' contains an empty lane name in '{spec}'",
            )
        if len(set(parts)) != len(parts):
            return BranchResolution(
                branch=branch,
                restricted=True,
                error=f"branch '{branch}' lists duplicate lane in '{spec}'",
            )
        unknown = [p for p in parts if p not in lane_map.lanes]
        if unknown:
            return BranchResolution(
                branch=branch,
                restricted=True,
                error=f"branch '{branch}' names unknown lane '{unknown[0]}' (not in tools/lanes.json)",
            )

        mixed = _mixed_lanes_text(lane_map, parts)
        if mixed is not None:
            return BranchResolution(
                branch=branch,
                restricted=True,
                error=f"branch '{branch}' {mixed} workspaces",
            )
        pairing = _lockfile_pairing(lane_map, parts)
        if pairing is not None:
            rule, pkg_lane, pair_err = pairing
            pkg_paths = lane_map.lanes[pkg_lane].paths if pkg_lane else ()
            if pair_err is None and not _DIGITS_RE.match(rest):
                pair_err = f"atomic dependency branch id {rest!r} must be a story number"
            if pair_err is None and (len(pkg_paths) != 1 or not pkg_paths[0].endswith("/**")):
                pair_err = f"atomic dependency lane {pkg_lane!r} must have a single '<dir>/**' path"
            if pair_err is not None:
                return BranchResolution(branch=branch, restricted=True, error=f"branch '{branch}': {pair_err}")
            pkg_dir = pkg_paths[0][: -len("/**")]
            return BranchResolution(
                branch=branch,
                restricted=True,
                lane_ids=tuple(parts),
                allowed_paths=(rule.lockfile, f"{pkg_dir}/{rule.manifest_name}"),
                shared_paths=lane_map.shared_paths,
                required_changed_paths=(rule.lockfile,),
                required_label=rule.requires_label,
            )

        all_pkgs: set[str] = set()
        for lid in parts:
            all_pkgs.update(touched_packages(lane_map, lid))

        extra_paths: list[str] = []
        required_label: str | None = None
        if len(parts) == 1:
            lane = lane_map.lanes[parts[0]]
            if len(all_pkgs) > 1 and not lane.multi_package_ok:
                return BranchResolution(
                    branch=branch,
                    restricted=True,
                    error=(
                        f"branch '{branch}' lane '{lane.id}' touches multiple packages "
                        f"({', '.join(sorted(all_pkgs))}) without multi_package_ok"
                    ),
                )
        elif len(all_pkgs) > 1:
            sanctioned = find_sanctioned_multi_package(lane_map, parts)
            if sanctioned is None:
                return BranchResolution(
                    branch=branch,
                    restricted=True,
                    error=(
                        f"branch '{branch}' touches multiple packages "
                        f"({', '.join(sorted(all_pkgs))}) with unsanctioned lane combination '{spec}'"
                    ),
                )
            extra_paths.extend(sanctioned.extra_paths)
            # coqui-next spans fail closed on the verified PR label (check_lanes.py reads it from
            # the trusted event). Flutter spans keep the claim-time label check only.
            spanned: set[str] = set()
            for lid in parts:
                spanned |= lane_workspaces(lane_map, lid)
            if spanned and "flutter" not in spanned:
                required_label = sanctioned.requires_label

        allowed = _dedupe(p for lid in parts for p in lane_map.lanes[lid].paths)
        allowed = _dedupe((*allowed, *extra_paths))
        generated = _dedupe(p for lid in parts for p in lane_map.lanes[lid].generated_paths)
        return BranchResolution(
            branch=branch,
            restricted=True,
            lane_ids=tuple(parts),
            allowed_paths=allowed,
            generated_paths=generated,
            shared_paths=lane_map.shared_paths,
            required_label=required_label,
        )

    if branch.startswith(story_prefix):
        rest = branch[len(story_prefix) :]
        if not _DIGITS_RE.match(rest):
            return BranchResolution(
                branch=branch,
                restricted=True,
                error=f"branch '{branch}' must match '{story_prefix}<number>'",
            )
        default_id = lane_map.branch_rules.story_default_lane
        lane = lane_map.lanes.get(default_id)
        if lane is None:
            return BranchResolution(
                branch=branch,
                restricted=True,
                error=f"branch '{branch}' references unknown story_default_lane '{default_id}'",
            )
        return BranchResolution(
            branch=branch,
            restricted=True,
            lane_ids=(default_id,),
            allowed_paths=lane.paths,
            generated_paths=lane.generated_paths,
            shared_paths=lane_map.shared_paths,
        )

    if branch.startswith(contracts_prefix):
        rest = branch[len(contracts_prefix) :]
        if not _DIGITS_RE.match(rest):
            return BranchResolution(
                branch=branch,
                restricted=True,
                error=f"branch '{branch}' must match '{contracts_prefix}<number>'",
            )
        owner_id = lane_map.branch_rules.contracts_owner_lane
        owner_lane = lane_map.lanes.get(owner_id)
        if owner_lane is None:
            return BranchResolution(
                branch=branch,
                restricted=True,
                error=f"branch '{branch}' references unknown contracts_owner_lane '{owner_id}'",
            )
        return BranchResolution(
            branch=branch,
            restricted=True,
            lane_ids=(owner_lane.id,),
            allowed_paths=_dedupe(
                (*owner_lane.paths, *lane_map.branch_rules.contracts_conformance_paths)
            ),
            generated_paths=owner_lane.generated_paths,
            shared_paths=lane_map.shared_paths,
            owner_paths=owner_lane.paths,
            required_lib_paths=lane_map.branch_rules.contracts_required_lib_paths,
            denied_paths=lane_map.branch_rules.contracts_denied_paths,
            conformance_max_changed_lines=lane_map.branch_rules.contracts_max_conformance_changed_lines,
            conformance_extensions=(".dart",),
        )

    return BranchResolution(
        branch=branch,
        restricted=False,
        shared_paths=lane_map.shared_paths,
    )


def format_allowed_summary(patterns: Sequence[str]) -> str:
    if not patterns:
        return "(no paths)"
    if len(patterns) == 1:
        return patterns[0]
    if len(patterns) == 2:
        return f"{patterns[0]} and {patterns[1]}"
    if len(patterns) <= 6:
        return f"{', '.join(patterns[:-1])}, and {patterns[-1]}"
    head = ", ".join(patterns[:4])
    return f"{head}, ... ({len(patterns)} patterns total)"


def check_changed_files(
    lane_map: LaneMap,
    resolution: BranchResolution,
    changed_files: Iterable[str],
    *,
    block_packages_on_unrestricted: bool = False,
    file_stats: dict[str, ChangedFileStat] | None = None,
    labels: Iterable[str] | None = None,
) -> list[tuple[str | None, str]]:
    """Check changed file paths against a BranchResolution.

    Returns a list of `(file_path_or_none, message)` violations.
    """
    if resolution.error is not None:
        return [(None, resolution.error)]

    files = [f for f in changed_files if f]
    if not files:
        return []

    violations: list[tuple[str | None, str]] = []
    if resolution.restricted:
        patterns = resolution.all_allowed_patterns
        summary = format_allowed_summary(patterns)
        allowed_files: list[str] = []
        for path in files:
            if any(match_pattern(pat, path) for pat in resolution.denied_paths):
                violations.append(
                    (
                        path,
                        f"branch '{resolution.branch}' may not modify locked/denied path '{path}'",
                    )
                )
                continue
            if any(match_pattern(pat, path) for pat in patterns):
                allowed_files.append(path)
                continue
            violations.append(
                (
                    path,
                    f"branch '{resolution.branch}' (lane {'+'.join(resolution.lane_ids)}) "
                    f"may not modify '{path}' (allowed: {summary})",
                )
            )
        if resolution.required_lib_paths or resolution.conformance_max_changed_lines is not None:
            exempt_patterns = (
                *resolution.owner_paths,
                *resolution.shared_paths,
                *resolution.generated_paths,
            )
            conformance_files = [
                path
                for path in allowed_files
                if not any(match_pattern(pat, path) for pat in exempt_patterns)
            ]
            if conformance_files:
                lib_touched = any(
                    match_pattern(pat, path)
                    for path in files
                    for pat in resolution.required_lib_paths
                )
                if resolution.required_lib_paths and not lib_touched:
                    lib_summary = format_allowed_summary(resolution.required_lib_paths)
                    for path in conformance_files:
                        violations.append(
                            (
                                path,
                                f"branch '{resolution.branch}' may edit '{path}' for conformance only "
                                f"alongside changes in {lib_summary}",
                            )
                        )
                for path in conformance_files:
                    if resolution.conformance_extensions and not path.endswith(
                        resolution.conformance_extensions
                    ):
                        exts = ", ".join(resolution.conformance_extensions)
                        violations.append(
                            (
                                path,
                                f"branch '{resolution.branch}' conformance edit on '{path}' "
                                f"must target {exts} files only",
                            )
                        )
                    stat = file_stats.get(path) if file_stats is not None else None
                    if stat is None:
                        violations.append(
                            (
                                path,
                                f"branch '{resolution.branch}' requires diff stats to verify "
                                f"conformance edit size/status on '{path}'",
                            )
                        )
                    elif stat.status != "M":
                        violations.append(
                            (
                                path,
                                f"branch '{resolution.branch}' conformance edit on '{path}' "
                                f"must modify an existing file in place (got status '{stat.status}')",
                            )
                        )
                    elif stat.is_binary or stat.added_lines is None or stat.deleted_lines is None:
                        violations.append(
                            (
                                path,
                                f"branch '{resolution.branch}' binary file '{path}' is not allowed "
                                "as a conformance edit",
                            )
                        )
                    elif (
                        resolution.conformance_max_changed_lines is not None
                        and (stat.added_lines + stat.deleted_lines)
                        > resolution.conformance_max_changed_lines
                    ):
                        changed_lines = stat.added_lines + stat.deleted_lines
                        violations.append(
                            (
                                path,
                                f"branch '{resolution.branch}' conformance edit on '{path}' "
                                f"changed {changed_lines} lines "
                                f"({stat.added_lines} added + {stat.deleted_lines} deleted), "
                                f"exceeding max {resolution.conformance_max_changed_lines}",
                            )
                        )
        if resolution.required_label is not None and resolution.required_label not in set(labels or ()):
            violations.append(
                (
                    None,
                    f"multi-lane branch '{resolution.branch}' requires the verified PR label "
                    f"'{resolution.required_label}'; CI must pass PR labels to check_lanes.py",
                )
            )
        missing = [p for p in resolution.required_changed_paths if p not in files]
        for path in missing:
            violations.append(
                (
                    path,
                    f"atomic dependency branch '{resolution.branch}' must change {path}",
                )
            )
    elif block_packages_on_unrestricted:
        prefixes = lane_map.package_root_prefixes or (lane_map.package_root_prefix,)
        lockfiles = {r.lockfile: r.owner_lane for r in lane_map.lockfile_rules.values()}
        for path in files:
            if path in lockfiles:
                violations.append(
                    (
                        path,
                        f"branch '{resolution.branch}' modifies '{path}', which is owned exclusively "
                        f"by lane '{lockfiles[path]}'. Use {lane_map.branch_rules.lane_prefix}<lane>/<n>.",
                    )
                )
                continue
            prefix = next((pre for pre in prefixes if path.startswith(pre)), None)
            if prefix is None:
                continue
            owner, _err = resolve_owner(lane_map, path)
            note = f" (owned by lane '{owner}')" if owner else ""
            violations.append(
                (
                    path,
                    f"branch '{resolution.branch}' modifies '{prefix}' with an unauthorized prefix. "
                    f"Use {lane_map.branch_rules.lane_prefix}<lane>/<n>, "
                    f"{lane_map.branch_rules.story_prefix}<n>, or "
                    f"{lane_map.branch_rules.contracts_prefix}<n>.{note}",
                )
            )

    if lane_map.workspaces:
        touched = {
            ws.name
            for path in files
            if not any(match_pattern(pat, path) for pat in resolution.shared_paths)
            for ws in lane_map.workspaces.values()
            if path.startswith(ws.root)
        }
        if len(touched) > 1:
            violations.append(
                (None, f"branch '{resolution.branch}' {_mixed_text(lane_map, touched)} edits")
            )
    return violations
