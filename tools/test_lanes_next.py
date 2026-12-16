#!/usr/bin/env python3
"""Tests for the coqui-next lane rules in tools/lanes.py. No network.

Run: python3 tools/test_lanes_next.py
"""
from __future__ import annotations

import copy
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
        self.assertEqual(kinds["ts_package"], 30)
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
            d["lanes"] = {k: v for k, v in d["lanes"].items() if not k.startswith("next-")}
        data = mutated(strip)
        self.assertEqual(load_errors(data), [])
        lm, errs = lanes.parse_lane_map(data)
        self.assertEqual(errs, [])
        self.assertEqual(lm.package_root_prefixes, ("coqui/packages/",))
        self.assertEqual(lm.workspaces, {})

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

    def check(self, branch: str, files: list[str], block: bool = True) -> list[str]:
        res = lanes.resolve_branch(self.lm, branch)
        return [msg for _p, msg in lanes.check_changed_files(self.lm, res, files, block_packages_on_unrestricted=block)]

    def test_single_next_lane(self) -> None:
        ui = "coqui-next/packages/core/ui/src/a.ts"
        self.assertEqual(self.check("lane/next-ui/1", [ui]), [])
        self.assertEqual(self.check("lane/next-ui/1", [ui, "coqui/requests/1572-x.md"]), [])
        stray = self.check("lane/next-ui/1", [ui, "coqui-next/packages/core/wiring/src/a.ts"])
        self.assertEqual(len(stray), 1)
        self.assertIn("may not modify 'coqui-next/packages/core/wiring/src/a.ts'", stray[0])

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
        self.assertEqual(self.check(branch, [LOCKFILE, manifest]), [])
        self.assertEqual(self.check(branch, [LOCKFILE, manifest, "coqui/requests/x.md"]), [])
        self.assertTrue(self.check(branch, [LOCKFILE, manifest, "coqui-next/packages/core/ui/src/index.ts"]))
        no_lock = self.check(branch, [manifest])
        self.assertTrue(any("must change coqui-next/pnpm-lock.yaml" in m for m in no_lock), no_lock)
        self.assertTrue(self.check(branch, [LOCKFILE, manifest, "coqui-next/package.json"]))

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


if __name__ == "__main__":
    unittest.main(verbosity=2)
