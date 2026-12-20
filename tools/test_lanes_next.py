#!/usr/bin/env python3
"""Tests for the coqui-next lane rules in tools/lanes.py. No network.

Run: python3 tools/test_lanes_next.py
"""
from __future__ import annotations

import copy
import importlib.util
import json
import sys
import tempfile
import unittest
from pathlib import Path

TOOLS_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS_DIR))

import lanes  # noqa: E402

LOCKFILE = "coqui-next/pnpm-lock.yaml"


def real_data() -> dict:
    return json.loads((TOOLS_DIR / "lanes.json").read_text(encoding="utf-8"))


def load_errors(data: dict) -> list[str]:
    """Write `data` to a temp file, load it, and return the validation errors (empty when valid)."""
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "lanes.json"
        path.write_text(json.dumps(data, indent=2), encoding="utf-8")
        try:
            lanes.load_lane_map(path, validate=True)
        except lanes.LaneMapError as exc:
            return str(exc).split("\n  - ")[1:]
    return []


def drop_next_lanes(d: dict) -> None:
    """Remove every coqui-next lane and the sanctioned spans that name one."""
    d["lanes"] = {k: v for k, v in d["lanes"].items() if not k.startswith("next-")}
    d["sanctioned_multi_package"] = {
        name: rule
        for name, rule in d.get("sanctioned_multi_package", {}).items()
        if not any(lid.startswith("next-") for combo in rule["combinations"] for lid in combo)
    }


def mutated(fn) -> dict:
    data = copy.deepcopy(real_data())
    fn(data)
    return data


class RealMapTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.lm = lanes.load_lane_map(TOOLS_DIR / "lanes.json", validate=True)

    def test_loads_with_zero_errors_and_expected_counts(self) -> None:
        self.assertEqual(lanes.validate_lane_map(self.lm), [])
        kinds: dict[str, int] = {}
        for lane in self.lm.lanes.values():
            kinds[lane.kind] = kinds.get(lane.kind, 0) + 1
        self.assertEqual(kinds["package"], 17)
        self.assertEqual(kinds["ts_package"], 31)
        self.assertEqual(kinds["ts_workspace"], 1)
        self.assertEqual(self.lm.package_root_prefix, "coqui/packages/")
        self.assertEqual(len(self.lm.package_root_prefixes), 7)
        self.assertEqual(set(self.lm.workspaces), {"flutter", "next"})
        self.assertEqual(self.lm.lockfile_rules["pnpm"].lockfile, LOCKFILE)

    def test_no_auto_merge_lanes(self) -> None:
        self.assertEqual(
            lanes.no_auto_merge_lanes(self.lm),
            frozenset({"coqui_contracts", "github", "next-contracts", "next-release", "next-retirement"}),
        )

    def test_next_lanes_do_not_conflict_across_workspaces_or_each_other(self) -> None:
        self.assertFalse(lanes.lanes_conflict(self.lm, "next-ui", "coqui_ui"))
        self.assertFalse(lanes.lanes_conflict(self.lm, "next-ui", "next-wiring"))
        self.assertFalse(lanes.lanes_conflict(self.lm, "next-workspace", "next-ui"))
        self.assertTrue(lanes.lanes_conflict(self.lm, "next-ui", "next-ui"))

    def test_map_without_new_keys_still_loads(self) -> None:
        def strip(d: dict) -> None:
            for key in ("package_root_prefixes", "workspaces", "lockfile_rules"):
                d.pop(key)
            drop_next_lanes(d)
        data = mutated(strip)
        self.assertEqual(load_errors(data), [])
        lm, errs = lanes.parse_lane_map(data)
        self.assertEqual(errs, [])
        self.assertEqual(lm.package_root_prefixes, ("coqui/packages/",))
        self.assertEqual(lm.workspaces, {})

    def test_flutter_workspace_does_not_require_pnpm(self) -> None:
        data = real_data()
        data["workspaces"].pop("next")
        data["package_root_prefixes"] = [data["package_root_prefix"]]
        data.pop("lockfile_rules")
        drop_next_lanes(data)
        self.assertEqual(load_errors(data), [])

    def test_no_auto_merge_must_be_bool(self) -> None:
        errs = load_errors(mutated(lambda d: d["lanes"]["docs"].update(no_auto_merge="yes")))
        self.assertTrue(any("no_auto_merge must be a boolean" in e for e in errs), errs)


class PrefixAndWorkspaceValidation(unittest.TestCase):
    def assert_rejected(self, fn, needle: str) -> None:
        errs = load_errors(mutated(fn))
        self.assertTrue(any(needle in e for e in errs), f"{needle!r} not in {errs}")

    def test_prefixes(self) -> None:
        self.assert_rejected(lambda d: d.update(package_root_prefixes=["coqui-next/packages/"]),
                             "must contain package_root_prefix")
        self.assert_rejected(lambda d: d["package_root_prefixes"].append("coqui/packages/"), "twice")
        self.assert_rejected(lambda d: d["package_root_prefixes"].append("coqui-next/zzz"), "ending with '/'")
        self.assert_rejected(lambda d: d["package_root_prefixes"].append("/coqui-next/zzz/"), "relative")
        self.assert_rejected(lambda d: d["package_root_prefixes"].append("elsewhere/pkgs/"), "not inside any workspace")
        self.assert_rejected(lambda d: d.update(package_root_prefixes="coqui/packages/"), "must be a list of strings")

    def test_workspaces(self) -> None:
        self.assert_rejected(lambda d: d["workspaces"]["next"].update(root="coqui-next"), "root must be a relative path")
        self.assert_rejected(lambda d: d["workspaces"]["next"].update(root="coqui/next/"), "roots overlap")
        self.assert_rejected(lambda d: d["workspaces"]["next"].update(package_kind="package"), "share package_kind")
        self.assert_rejected(lambda d: d["workspaces"]["next"].update(package_kind=""), "package_kind must be")
        self.assert_rejected(lambda d: d["workspaces"]["next"]["package_roots"].append("coqui-next/x/**"), "must not contain '**'")
        self.assert_rejected(lambda d: d["workspaces"]["next"]["package_roots"].append("other/x"), "must start with root")
        self.assert_rejected(lambda d: d["workspaces"]["next"]["package_roots"].append("coqui-next//x"), "package_roots")

    def test_lane_paths_must_be_package_roots(self) -> None:
        self.assert_rejected(
            lambda d: d["lanes"]["next-ui"].update(paths=["coqui-next/packages/other/ui/**"]),
            "is not a package root of workspace 'next'",
        )
        self.assert_rejected(
            lambda d: d["lanes"]["next-ui"].update(paths=["coqui-next/packages/core/ui/src/**"]),
            "is not a package root of workspace 'next'",
        )
        self.assert_rejected(
            lambda d: d["lanes"].update(odd={"kind": "package", "paths": ["coqui-next/packages/core/odd/**"]}),
            "is not a package root of workspace 'flutter'",
        )
        self.assert_rejected(
            lambda d: d["lanes"].update(odd={"kind": "ts_package", "paths": ["coqui/packages/core/odd/**"]}),
            "is not a package root of workspace 'next'",
        )

    def test_lane_spanning_both_workspaces_is_rejected(self) -> None:
        self.assert_rejected(
            lambda d: d["lanes"].update(both={"kind": "non_package", "paths": ["coqui/zzz/**", "coqui-next/zzz/**"]}),
            "mixes Flutter (coqui/) and TypeScript (coqui-next/)",
        )

    def test_primary_overlap_is_ambiguous_even_with_conflicts_with(self) -> None:
        def add(d: dict) -> None:
            d["lanes"]["next-ui"]["conflicts_with"] = ["twin"]
            d["lanes"]["twin"] = {"kind": "non_package", "paths": ["coqui-next/packages/core/ui/**"],
                                  "conflicts_with": ["next-ui"]}
        errs = load_errors(mutated(add))
        hits = [e for e in errs if "ambiguous ownership" in e]
        self.assertEqual(len(hits), 1, errs)
        self.assertIn("coqui-next/packages/core/ui/", hits[0])
        self.assertFalse(any("overlapping concurrent lanes" in e for e in errs), errs)

    def test_child_lane_overlap_is_not_ambiguous(self) -> None:
        self.assertEqual(load_errors(real_data()), [])  # feature_library.reader has a parent

    def test_empty_or_incomplete_prefixes_rejected(self) -> None:
        self.assert_rejected(lambda d: d.update(package_root_prefixes=[]), "non-empty")
        self.assert_rejected(
            lambda d: d["package_root_prefixes"].remove("coqui-next/packages/"),
            "is not covered by any package_root_prefixes",
        )
        self.assert_rejected(
            lambda d: d["workspaces"]["flutter"].update(unguarded_roots=["coqui/nope"]), "is not in package_roots"
        )
        self.assert_rejected(lambda d: d["workspaces"]["flutter"].pop("unguarded_roots"), "coqui/app")

    def test_lockfile_exclusivity_across_every_permission(self) -> None:
        self.assert_rejected(lambda d: d["lockfile_rules"]["pnpm"].update(manifest_name="**"), "literal file name")
        self.assert_rejected(lambda d: d["lockfile_rules"]["pnpm"].update(manifest_name="a/b.json"), "literal file name")
        self.assert_rejected(lambda d: d["lockfile_rules"]["pnpm"].update(manifest_name=".."), "literal file name")
        self.assert_rejected(lambda d: d["shared_paths"].append(LOCKFILE), "exclusively owned")

        def gen(d: dict) -> None:
            d["generated_path_groups"]["g"] = [LOCKFILE]
            d["lanes"]["next-ui"]["generated_group"] = "g"
        self.assert_rejected(gen, "exclusively owned")

        def extra(d: dict) -> None:
            d["sanctioned_multi_package"]["platform_app"]["extra_paths"] = [LOCKFILE]
        self.assert_rejected(extra, "exclusively owned")

    def test_ts_package_single_path_and_generated_overlap(self) -> None:
        self.assert_rejected(
            lambda d: d["lanes"]["next-ui"]["paths"].append("coqui-next/packages/core/extra/**"), "exactly one path"
        )

        def gen(d: dict) -> None:
            d["generated_path_groups"]["g"] = ["coqui-next/assets/town-scenes/out/**"]
            d["lanes"]["next-asset-pipeline"]["generated_group"] = "g"
        self.assert_rejected(gen, "overlap lane 'next-town-scenes'")
        lm, parse_errors = lanes.parse_lane_map(mutated(gen))
        self.assertEqual(parse_errors, [])
        self.assertTrue(lanes.lanes_conflict(lm, "next-asset-pipeline", "next-town-scenes"))
        self.assertTrue(lanes.lanes_conflict(lm, "next-town-scenes", "next-asset-pipeline"))

    def test_ts_package_requires_concrete_directory(self) -> None:
        def template(d: dict) -> None:
            d.setdefault("templates", {})["next-core"] = {
                "kind": "ts_package", "paths": ["coqui-next/packages/core/{package}/**"],
            }
            d["lanes"]["next-ui"] = {"template": "next-core", "params": {"package": "ui*"}}

        self.assert_rejected(template, "must be a concrete package directory")
        for path in ("coqui-next/packages/core/ui*/**", "coqui-next/packages/core/ui"):
            with self.subTest(path=path):
                self.assert_rejected(
                    lambda d: d["lanes"]["next-ui"].update(paths=[path]),
                    "must be a concrete package directory",
                )

    def test_generated_groups_cannot_overlap_between_lanes(self) -> None:
        directory = "coqui-next/assets/manifests"
        path = f"{directory}/town/scene.json"
        for relation in ({}, {"conflicts_with": ["next-asset-pipeline"]}, {"parents": ["next-asset-pipeline"]}):
            with self.subTest(relation=relation):
                data = real_data()
                data["generated_path_groups"]["town_outputs"] = [f"{directory}/t*/**", path]
                data["lanes"]["next-ui"].update(generated_group="town_outputs", **relation)
                errors = load_errors(data)
                self.assertEqual(len(errors), 1, errors)
                self.assertIn("overlapping generated_paths of lanes", errors[0])
                self.assertIn("next-asset-pipeline", errors[0])
                self.assertIn("next-ui", errors[0])

                lm, parse_errors = lanes.parse_lane_map(data)
                self.assertEqual(parse_errors, [])
                self.assertTrue(lanes.lanes_conflict(lm, "next-asset-pipeline", "next-ui"))
                if "parents" in relation:
                    self.assertEqual(lanes.resolve_owner(lm, path), ("next-asset-pipeline", None))
                else:
                    self.assertCountEqual(lanes.owners_of(lm, path), ["next-asset-pipeline", "next-ui"])
                    owner, err = lanes.resolve_owner(lm, path)
                    self.assertIsNone(owner)
                    self.assertIn("ambiguous ownership", err)

    def test_shared_paths_cannot_overlap_workspace_package_roots(self) -> None:
        for workspace, path in (
            ("flutter", "coqui/packages/**"),
            ("flutter", "coqui/packages/core/future_package/lib/*.dart"),
            ("flutter", "coqui/a*/lib/main.dart"),
            ("next", "coqui-next/**"),
            ("next", "coqui-next/packages/core/future-package/src/*.ts"),
        ):
            with self.subTest(workspace=workspace, path=path):
                errors = load_errors(mutated(lambda d: d["shared_paths"].append(path)))
                self.assertTrue(
                    any(f"shared_paths {path!r} overlaps package root" in e and
                        f"of workspace {workspace!r}" in e for e in errors),
                    errors,
                )

    def test_ts_workspace_requires_canonical_pnpm_rule(self) -> None:
        self.assert_rejected(lambda d: d.pop("lockfile_rules"), "workspace 'next' requires lockfile_rules.pnpm")
        for field, value, expected in (
            ("workspace", "flutter", "next"),
            ("manifest_name", "manifest.json", "package.json"),
            ("lockfile", "coqui-next/package.json", LOCKFILE),
        ):
            with self.subTest(field=field):
                self.assert_rejected(
                    lambda d: d["lockfile_rules"]["pnpm"].update({field: value}),
                    f"lockfile_rules.pnpm.{field} must be {expected!r}",
                )

    def test_lockfile_rules(self) -> None:
        self.assert_rejected(lambda d: d["lockfile_rules"]["pnpm"].update(owner_lane="nope"), "unknown lane")
        self.assert_rejected(lambda d: d["lockfile_rules"]["pnpm"].update(workspace="nope"), "unknown workspace")
        self.assert_rejected(lambda d: d["lockfile_rules"]["pnpm"].update(lockfile="coqui-next/*.yaml"), "literal file path")
        self.assert_rejected(lambda d: d["lockfile_rules"]["pnpm"].update(manifest_name=""), "manifest_name")
        self.assert_rejected(
            lambda d: d["lockfile_rules"]["pnpm"].update(lockfile="coqui-next/packages/core/ui/pnpm-lock.yaml"),
            "must be exclusively owned by lane 'next-workspace'",
        )
        self.assert_rejected(
            lambda d: d["lanes"].update(locker={"kind": "non_package", "paths": ["coqui-next/pnpm-lock.yaml"]}),
            "must be exclusively owned by lane 'next-workspace'",
        )


class OwnerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.lm = lanes.load_lane_map(TOOLS_DIR / "lanes.json", validate=True)

    def test_owners(self) -> None:
        self.assertEqual(lanes.owners_of(self.lm, "coqui-next/packages/core/ui/src/a.ts"), ["next-ui"])
        self.assertEqual(lanes.resolve_owner(self.lm, "coqui-next/packages/core/ui/src/a.ts"), ("next-ui", None))
        self.assertEqual(lanes.resolve_owner(self.lm, LOCKFILE), ("next-workspace", None))
        self.assertEqual(lanes.resolve_owner(self.lm, "coqui/packages/core/coqui_ui/lib/a.dart"), ("coqui_ui", None))

    def test_generated_owner(self) -> None:
        path = "coqui-next/assets/manifests/town/scene.json"
        self.assertEqual(lanes.owners_of(self.lm, path), ["next-asset-pipeline"])
        self.assertEqual(lanes.resolve_owner(self.lm, path), ("next-asset-pipeline", None))

    def test_unowned_under_prefix(self) -> None:
        owner, err = lanes.resolve_owner(self.lm, "coqui-next/packages/core/newpkg/a.ts")
        self.assertIsNone(owner)
        self.assertIn("unowned package path", err)

    def test_outside_every_prefix(self) -> None:
        self.assertEqual(lanes.resolve_owner(self.lm, "somewhere/else.txt"), (None, None))

    def test_ambiguous_owner(self) -> None:
        data = real_data()
        data["lanes"]["twin"] = {"kind": "non_package", "paths": ["coqui-next/packages/core/ui/**"]}
        lm, errs = lanes.parse_lane_map(data)
        self.assertEqual(errs, [])
        owner, err = lanes.resolve_owner(lm, "coqui-next/packages/core/ui/a.ts")
        self.assertIsNone(owner)
        self.assertIn("ambiguous ownership", err)


class BranchTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.lm = lanes.load_lane_map(TOOLS_DIR / "lanes.json", validate=True)

    def check(self, branch: str, files: list[str], block: bool = True, labels=None) -> list[str]:
        res = lanes.resolve_branch(self.lm, branch)
        return [
            msg
            for _p, msg in lanes.check_changed_files(
                self.lm, res, files, block_packages_on_unrestricted=block, labels=labels
            )
        ]

    def test_single_next_lane(self) -> None:
        ui = "coqui-next/packages/core/ui/src/a.ts"
        self.assertEqual(self.check("lane/next-ui/1", [ui]), [])
        self.assertEqual(self.check("lane/next-ui/1", [ui, "coqui/requests/1572-x.md"]), [])
        stray = self.check("lane/next-ui/1", [ui, "coqui-next/packages/core/wiring/src/a.ts"])
        self.assertEqual(len(stray), 1)
        self.assertIn("may not modify 'coqui-next/packages/core/wiring/src/a.ts'", stray[0])

    def test_quest_generator_and_call_relay_lanes_are_separate(self) -> None:
        quest = "coqui-next/services/quest-generator/src/index.ts"
        relay = "coqui-next/services/call-relay/src/index.ts"
        quest_branch = "lane/next-quest-generator/1978"
        relay_branch = "lane/next-call-relay/1604"

        self.assertEqual(lanes.resolve_owner(self.lm, quest), ("next-quest-generator", None))
        self.assertEqual(lanes.resolve_owner(self.lm, relay), ("next-call-relay", None))
        self.assertEqual(self.check(quest_branch, [quest]), [])
        self.assertEqual(self.check(relay_branch, [relay]), [])
        for branch, stray_path in ((quest_branch, relay), (relay_branch, quest)):
            with self.subTest(branch=branch, path=stray_path):
                violations = self.check(branch, [stray_path])
                self.assertEqual(len(violations), 1)
                self.assertIn(f"may not modify '{stray_path}'", violations[0])

    def test_mixed_lane_branches_error(self) -> None:
        res = lanes.resolve_branch(self.lm, "lane/coqui_ui+next-ui/1")
        self.assertIn("mixes Flutter (coqui/) and TypeScript (coqui-next/)", res.error)
        res = lanes.resolve_branch(self.lm, "lane/next-ui+next-wiring/1")
        self.assertIn("unsanctioned", res.error)

    def test_workspace_lane_owns_lockfile_and_root_files(self) -> None:
        self.assertEqual(self.check("lane/next-workspace/1", [LOCKFILE, "coqui-next/package.json"]), [])
        self.assertTrue(self.check("lane/next-ui/1", [LOCKFILE]))
        self.assertTrue(self.check("lane/next-workspace/1", ["coqui-next/packages/core/ui/src/a.ts"]))

    def test_atomic_dependency_branch(self) -> None:
        branch = "lane/next-ui+next-workspace/1"
        res = lanes.resolve_branch(self.lm, branch)
        self.assertIsNone(res.error)
        self.assertEqual(res.allowed_paths, (LOCKFILE, "coqui-next/packages/core/ui/package.json"))
        self.assertEqual(res.required_changed_paths, (LOCKFILE,))
        manifest = "coqui-next/packages/core/ui/package.json"
        ok = ["multi-package-ok"]
        self.assertEqual(res.required_label, "multi-package-ok")
        self.assertEqual(self.check(branch, [LOCKFILE, manifest], labels=ok), [])
        self.assertEqual(self.check(branch, [LOCKFILE, manifest, "coqui/requests/x.md"], labels=ok), [])
        self.assertTrue(self.check(branch, [LOCKFILE, manifest, "coqui-next/packages/core/ui/src/index.ts"], labels=ok))
        no_lock = self.check(branch, [manifest], labels=ok)
        self.assertTrue(any("must change coqui-next/pnpm-lock.yaml" in m for m in no_lock), no_lock)
        self.assertTrue(self.check(branch, [LOCKFILE, manifest, "coqui-next/package.json"], labels=ok))

    def test_atomic_dependency_fails_closed_without_verified_label(self) -> None:
        branch = "lane/next-ui+next-workspace/712"
        files = [LOCKFILE, "coqui-next/packages/core/ui/package.json"]
        for labels in (None, [], ["other"]):
            msgs = self.check(branch, files, labels=labels)
            self.assertEqual(len(msgs), 1, msgs)
            self.assertIn("requires the verified PR label 'multi-package-ok'", msgs[0])
            self.assertIn("check_lanes.py", msgs[0])
        self.assertEqual(self.check(branch, files, labels=["multi-package-ok"]), [])

    def test_atomic_dependency_branch_id_must_be_numeric(self) -> None:
        res = lanes.resolve_branch(self.lm, "lane/next-ui+next-workspace/oops")
        self.assertIn("must be a story number", res.error)

    def test_workspace_lane_rejects_root_source(self) -> None:
        self.assertTrue(self.check("lane/next-workspace/1574", ["coqui-next/main.ts"]))
        self.assertTrue(self.check("lane/next-workspace/1574", [LOCKFILE, "coqui-next/main.ts"]))
        self.assertTrue(self.check("lane/next-town-scenes/1588", ["coqui-next/assets/manifests/x.json"]))

    def test_story_declared_paths_accept_sample_files(self) -> None:
        """Each story's own path, written out here independent of lanes.json."""
        core, feat = "coqui-next/packages/core/", "coqui-next/packages/features/"
        table = [
            (1575, "next-guardrails", ["coqui-next/tools/guardrails"]),
            (1577, "next-parity", ["coqui-next/tools/parity"]),
            (1578, "next-contracts", [core + "contracts"]),
            (1579, "next-ui", [core + "ui"]),
            (1580, "next-wiring", [core + "wiring"]),
            (1581, "next-testing", [core + "testing"]),
            (1582, "next-progress", [core + "progress"]),
            (1583, "next-content", [core + "content"]),
            (1584, "next-platform", [core + "platform"]),
            (1586, "next-world", [core + "world"]),
            (1587, "next-asset-pipeline",
             ["coqui-next/tools/asset-pipeline", "coqui-next/assets/manifests", "coqui-next/assets/notices"]),
            (1588, "next-town-scenes", ["coqui-next/assets/town-scenes"]),
            (1589, "next-town-overlays", ["coqui-next/assets/town-overlays"]),
            (1590, "next-town-stage", ["coqui-next/packages/rendering/town-stage"]),
            (1591, "next-visual-qa", ["coqui-next/e2e/town-visual-qa"]),
            (1593, "next-app", ["coqui-next/apps/coqui"]),
            (1594, "next-feature-words", [feat + "words"]),
            (1595, "next-feature-review", [feat + "review"]),
            (1596, "next-feature-check", [feat + "check"]),
            (1597, "next-feature-library", [feat + "library"]),
            (1599, "next-feature-video", [feat + "video"]),
            (1600, "next-feature-profile", [feat + "profile"]),
            (1601, "next-feature-town", [feat + "town"]),
            (1602, "next-feature-speaking", [feat + "speaking"]),
            (1598, "next-caption-proxy", ["coqui-next/services/caption-proxy"]),
            (1604, "next-call-relay", ["coqui-next/services/call-relay"]),
            (1606, "next-content-tools", ["coqui-next/tools/content-verification"]),
            (1609, "next-e2e", ["coqui-next/e2e/acceptance"]),
        ]
        for n, lane, dirs in table:
            for d in dirs:
                with self.subTest(story=n, lane=lane, dir=d):
                    self.assertEqual(self.check(f"lane/{lane}/{n}", [f"{d}/src/index.ts"]), [])
        for f in ("package.json", "pnpm-workspace.yaml", "pnpm-lock.yaml", "tsconfig.base.json", "eslint.config.mjs"):
            with self.subTest(story=1574, file=f):
                self.assertEqual(self.check("lane/next-workspace/1574", [f"coqui-next/{f}"]), [])

    def test_owner_pairing_must_be_exactly_one_package_lane(self) -> None:
        for branch in ("lane/next-workspace+next-ui+next-wiring/1", "lane/docs+next-workspace/1"):
            with self.subTest(branch=branch):
                res = lanes.resolve_branch(self.lm, branch)
                self.assertIsNotNone(res.error)

    def test_unrestricted_branch_cannot_touch_next_packages_or_lockfile(self) -> None:
        msgs = self.check("tool/263", ["coqui-next/packages/core/ui/x.ts"])
        self.assertEqual(len(msgs), 1)
        self.assertIn("coqui-next/packages/", msgs[0])
        self.assertIn("(owned by lane 'next-ui')", msgs[0])
        msgs = self.check("tool/263", [LOCKFILE])
        self.assertEqual(len(msgs), 1)
        self.assertIn("owned exclusively by lane 'next-workspace'", msgs[0])
        for prefix_path in ("coqui-next/apps/coqui/a.ts", "coqui-next/assets/town-scenes/a.png",
                            "coqui-next/services/call-relay/a.ts", "coqui-next/tools/parity/a.ts",
                            "coqui-next/e2e/acceptance/a.ts", "coqui-next/packages/core/newpkg/a.ts"):
            self.assertEqual(len(self.check("tool/263", [prefix_path])), 1, prefix_path)
        self.assertEqual(self.check("tool/263", ["coqui-next/packages/core/ui/x.ts"], block=False), [])

    def test_unrestricted_mixed_workspace_edits(self) -> None:
        msgs = self.check("tool/263", ["coqui/tool/x", "coqui-next/package.json"])
        self.assertEqual(len(msgs), 1)
        self.assertIn("mixes Flutter (coqui/) and TypeScript (coqui-next/)", msgs[0])
        self.assertEqual(self.check("tool/263", ["coqui/tool/x", "coqui/requests/a.md"]), [])
        self.assertEqual(self.check("tool/263", ["coqui-next/package.json", "coqui/requests/a.md"]), [])

    def test_flutter_regressions(self) -> None:
        res = lanes.resolve_branch(self.lm, "lane/feature_words/1")
        self.assertTrue(res.restricted)
        self.assertEqual(self.check("lane/feature_words/1", ["coqui/packages/features/feature_words/lib/a.dart"]), [])
        self.assertTrue(self.check("lane/feature_words/1", ["coqui/packages/features/feature_town/lib/a.dart"]))
        res = lanes.resolve_branch(self.lm, "lane/app+coqui_platform/1")
        self.assertIsNone(res.error)
        self.assertEqual(
            self.check("lane/app+coqui_platform/1",
                       ["coqui/app/lib/a.dart", "coqui/packages/core/coqui_platform/lib/a.dart"]), [])
        msgs = self.check("tool/263", ["coqui/packages/core/coqui_ui/lib/a.dart"])
        self.assertEqual(len(msgs), 1)
        self.assertIn("coqui/packages/", msgs[0])
        self.assertIn("owned by lane 'coqui_ui'", msgs[0])
        self.assertEqual(self.check("tool/263", ["tools/board.py"]), [])


class IssueLaneTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.lm = lanes.load_lane_map(TOOLS_DIR / "lanes.json", validate=True)

    def test_dependency_pair_needs_label(self) -> None:
        err = lanes.validate_issue_lanes(self.lm, ["next-ui", "next-workspace"], [])
        self.assertIn("multi-package-ok", err)
        self.assertIsNone(lanes.validate_issue_lanes(self.lm, ["next-ui", "next-workspace"], ["multi-package-ok"]))
        self.assertEqual(lanes.branch_for_lanes(self.lm, 712, ["next-ui", "next-workspace"]),
                         "lane/next-ui+next-workspace/712")

    def test_bad_owner_combinations(self) -> None:
        label = ["multi-package-ok"]
        for ids in (["next-workspace", "next-ui", "next-wiring"], ["next-workspace", "docs"]):
            with self.subTest(ids=ids):
                self.assertIsNotNone(lanes.validate_issue_lanes(self.lm, ids, label))
        err = lanes.validate_issue_lanes(self.lm, ["coqui_ui", "next-ui"], label)
        self.assertIn("mixes Flutter (coqui/) and TypeScript (coqui-next/)", err)
        err = lanes.validate_issue_lanes(self.lm, ["next-ui", "next-wiring"], label)
        self.assertIn("not a sanctioned multi-package combination", err)

    def test_single_next_lanes_and_flutter_pairs_still_valid(self) -> None:
        for lid in ("next-ui", "next-workspace", "next-town-stage"):
            self.assertIsNone(lanes.validate_issue_lanes(self.lm, [lid], []))
        self.assertIsNone(lanes.validate_issue_lanes(self.lm, ["app", "coqui_platform"], ["multi-package-ok"]))
        self.assertIsNotNone(lanes.validate_issue_lanes(self.lm, ["app", "coqui_platform"], []))


def _issue(number: int, label_names: list[str]) -> dict:
    return {"number": number, "title": f"story {number}", "labels": [{"name": n} for n in label_names]}


def _load_check_lanes():
    spec = importlib.util.spec_from_file_location(
        "check_lanes", TOOLS_DIR.parent / ".github" / "scripts" / "check_lanes.py"
    )
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class NextTownSliceTests(unittest.TestCase):
    """#1895: next_town_slice lets one story fix 3D Town stage + feature (+ visual QA) together."""

    STAGE = "coqui-next/packages/rendering/town-stage/src/rooms.ts"
    FEATURE = "coqui-next/packages/features/town/src/hud.tsx"
    QA = "coqui-next/e2e/town-visual-qa/src/family-house.spec.ts"
    PAIR = ["next-feature-town", "next-town-stage"]
    TRIO = ["next-feature-town", "next-town-stage", "next-visual-qa"]
    OK = ["multi-package-ok"]

    @classmethod
    def setUpClass(cls) -> None:
        cls.lm = lanes.load_lane_map(TOOLS_DIR / "lanes.json", validate=True)
        cls.check_lanes = _load_check_lanes()

    def check(self, branch: str, files: list[str], labels=None) -> list[str]:
        res = lanes.resolve_branch(self.lm, branch)
        return [
            msg
            for _p, msg in lanes.check_changed_files(
                self.lm, res, files, block_packages_on_unrestricted=True, labels=labels
            )
        ]

    def test_rule_is_registered(self) -> None:
        rule = self.lm.sanctioned_multi_package["next_town_slice"]
        self.assertEqual(rule.combinations, (tuple(self.PAIR), tuple(self.TRIO)))
        self.assertEqual(rule.branch_style, "lane")
        self.assertEqual(rule.requires_label, "multi-package-ok")
        self.assertEqual(rule.extra_paths, ())
        self.assertIs(lanes.find_sanctioned_multi_package(self.lm, reversed(self.TRIO)), rule)

    def test_branches_resolve_with_required_label(self) -> None:
        cases = (
            ("lane/next-feature-town+next-town-stage/1895", self.PAIR, [self.STAGE, self.FEATURE]),
            ("lane/next-feature-town+next-town-stage+next-visual-qa/1895", self.TRIO,
             [self.STAGE, self.FEATURE, self.QA]),
        )
        for branch, ids, files in cases:
            with self.subTest(branch=branch):
                res = lanes.resolve_branch(self.lm, branch)
                self.assertIsNone(res.error)
                self.assertEqual(res.lane_ids, tuple(ids))
                self.assertEqual(res.required_label, "multi-package-ok")
                for lid in ids:
                    for pat in self.lm.lanes[lid].paths:
                        self.assertIn(pat, res.allowed_paths)
                self.assertEqual(self.check(branch, files, labels=self.OK), [])
                self.assertEqual(self.check(branch, [*files, "coqui/requests/1895-x.md"], labels=self.OK), [])
                # CI (check_lanes.py) accepts the span once the label is carried.
                self.assertEqual(self.check_lanes._next_branch_violations(self.lm, res), [])

    def test_fails_closed_without_verified_label(self) -> None:
        branch = "lane/next-feature-town+next-town-stage/1895"
        for labels in (None, [], ["other"]):
            with self.subTest(labels=labels):
                msgs = self.check(branch, [self.STAGE, self.FEATURE], labels=labels)
                self.assertEqual(len(msgs), 1, msgs)
                self.assertIn("requires the verified PR label 'multi-package-ok'", msgs[0])

    def test_rejects_files_outside_constituent_lanes(self) -> None:
        pair = "lane/next-feature-town+next-town-stage/1895"
        trio = "lane/next-feature-town+next-town-stage+next-visual-qa/1895"
        strays = (
            "coqui-next/packages/core/content/src/a.ts",
            "coqui-next/packages/core/contracts/src/a.ts",
            "coqui-next/assets/town-scenes/rooms/a.json",
            "coqui-next/apps/coqui/src/main.tsx",
            LOCKFILE,
            "docs/x.md",
            "tools/lanes.json",
        )
        for branch in (pair, trio):
            for stray in strays:
                with self.subTest(branch=branch, stray=stray):
                    msgs = self.check(branch, [self.STAGE, stray], labels=self.OK)
                    self.assertTrue(any(f"'{stray}'" in m for m in msgs), msgs)
        # The pair does not reach visual QA; only the trio does.
        msgs = self.check(pair, [self.STAGE, self.QA], labels=self.OK)
        self.assertTrue(any(self.QA in m for m in msgs), msgs)
        mixed = self.check(pair, [self.STAGE, "coqui/packages/features/feature_town/lib/a.dart"], labels=self.OK)
        self.assertTrue(mixed)

    def test_unsanctioned_combinations_still_rejected(self) -> None:
        for extra in ("next-content", "next-contracts", "next-app", "next-town-scenes"):
            for base in (self.PAIR, self.TRIO):
                ids = sorted([*base, extra])
                branch = f"lane/{'+'.join(ids)}/1895"
                with self.subTest(branch=branch):
                    res = lanes.resolve_branch(self.lm, branch)
                    self.assertIsNotNone(res.error)
                    self.assertIn("unsanctioned", res.error)
                    err = lanes.validate_issue_lanes(self.lm, ids, self.OK)
                    self.assertIn("not a sanctioned multi-package combination", err)
        for ids in (["next-town-stage", "next-visual-qa"], ["next-feature-town", "next-visual-qa"]):
            with self.subTest(ids=ids):
                self.assertIsNotNone(lanes.resolve_branch(self.lm, f"lane/{'+'.join(ids)}/1895").error)
                self.assertIsNotNone(lanes.validate_issue_lanes(self.lm, ids, self.OK))
        res = lanes.resolve_branch(self.lm, "lane/next-feature-town+next-town-stage/oops")
        self.assertIsNone(res.error)
        self.assertTrue(self.check_lanes._next_branch_violations(self.lm, res))

    def test_flutter_sanctioned_pairs_keep_claim_time_label_only(self) -> None:
        res = lanes.resolve_branch(self.lm, "lane/app+coqui_platform/1")
        self.assertIsNone(res.error)
        self.assertIsNone(res.required_label)

    def test_issue_validation_and_branch_generation(self) -> None:
        for ids in (self.PAIR, self.TRIO):
            with self.subTest(ids=ids):
                self.assertIn("multi-package-ok", lanes.validate_issue_lanes(self.lm, ids, []))
                self.assertIsNone(lanes.validate_issue_lanes(self.lm, ids, self.OK))
                self.assertIsNone(lanes.validate_issue_lanes(self.lm, list(reversed(ids)), self.OK))
                self.assertEqual(lanes.branch_for_lanes(self.lm, 1895, list(reversed(ids))),
                                 f"lane/{'+'.join(ids)}/1895")

    def test_board_claim_locks_every_constituent_lane(self) -> None:
        import board  # noqa: E402  (tools/board.py; no network in evaluate_claim)

        ready = ["type:story", "status:ready", "agent:claude"]
        trio_lanes = [f"lane:{lid}" for lid in self.TRIO]
        branch, err = board.evaluate_claim(self.lm, _issue(1900, [*ready, *trio_lanes]), "claude", [])
        self.assertIsNone(branch)
        self.assertIn("multi-package-ok", err)
        branch, err = board.evaluate_claim(self.lm, _issue(1900, [*ready, *trio_lanes, *self.OK]), "claude", [])
        self.assertIsNone(err)
        self.assertEqual(branch, "lane/next-feature-town+next-town-stage+next-visual-qa/1900")
        self.assertEqual(board.branch_for(1900, trio_lanes, self.lm), branch)

        held = [_issue(1900, ["type:story", "status:claimed", "agent:claude", *trio_lanes, *self.OK])]
        for lid in self.TRIO:
            with self.subTest(single=lid):
                _b, err = board.evaluate_claim(self.lm, _issue(1901, [*ready, f"lane:{lid}"]), "claude", held)
                self.assertIsNotNone(err)
                self.assertIn(f"lane:{lid}", err)
                self.assertIn("#1900", err)
        pair = _issue(1902, [*ready, "lane:next-feature-town", "lane:next-town-stage", *self.OK])
        _b, err = board.evaluate_claim(self.lm, pair, "claude", held)
        self.assertIn("#1900", err)
        # A held single lane blocks the slice too.
        held_stage = [_issue(1903, ["type:story", "status:in-review", "agent:codex", "lane:next-town-stage"])]
        _b, err = board.evaluate_claim(self.lm, pair, "claude", held_stage)
        self.assertIn("#1903", err)
        # Unrelated next lanes stay free.
        branch, err = board.evaluate_claim(self.lm, _issue(1904, [*ready, "lane:next-content"]), "claude", held)
        self.assertIsNone(err)
        self.assertEqual(branch, "lane/next-content/1904")


if __name__ == "__main__":
    unittest.main(verbosity=2)
