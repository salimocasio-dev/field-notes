#!/usr/bin/env python3
"""Glob pattern validation, matching, and exact regular-language overlap detection.

Split out of `tools/lanes.py` (which re-exports every name) to keep each tool file
under the 1,500-line limit. Pure Python 3 standard library only.
"""

from __future__ import annotations

import re
from collections import deque
from dataclasses import dataclass

# ---------------------------------------------------------------------------
# Pattern validation, matching, and exact regular-language overlap detection
# ---------------------------------------------------------------------------


def validate_pattern(pattern: str) -> str | None:
    """Validate a repo-relative glob pattern. Returns an error string or None."""
    if not isinstance(pattern, str) or not pattern:
        return "pattern must be a non-empty string"
    if "\\" in pattern:
        return f"pattern {pattern!r} must use POSIX '/' separators, not '\\'"
    if pattern.startswith("/"):
        return f"pattern {pattern!r} must not start with '/'"
    if pattern.endswith("/"):
        return f"pattern {pattern!r} must not end with '/' (use '/**' for directories)"
    segments = pattern.split("/")
    for idx, seg in enumerate(segments):
        if not seg:
            return f"pattern {pattern!r} contains an empty path segment"
        if seg in (".", ".."):
            return f"pattern {pattern!r} contains disallowed segment {seg!r}"
        if "**" in seg:
            if seg != "**":
                return f"pattern {pattern!r} uses '**' inside segment {seg!r}; only trailing '/**' is allowed"
            if idx != len(segments) - 1 or len(segments) < 2:
                return f"pattern {pattern!r} may only use '**' as a trailing '/**'"
    return None


def _match_segment(pat_seg: str, val_seg: str) -> bool:
    if "*" not in pat_seg:
        return pat_seg == val_seg
    parts = [re.escape(part) for part in pat_seg.split("*")]
    regex = "^" + "[^/]*".join(parts) + "$"
    return re.match(regex, val_seg) is not None


def match_pattern(pattern: str, path: str) -> bool:
    """Return True if repo-relative file path matches pattern."""
    if not path or path.startswith("/") or path.endswith("/") or "\\" in path:
        return False
    p_segs = pattern.split("/")
    f_segs = path.split("/")
    if any(not s or s in (".", "..") for s in f_segs):
        return False
    if p_segs[-1] == "**":
        prefix = p_segs[:-1]
        if len(f_segs) <= len(prefix):
            return False
        return all(_match_segment(p, f) for p, f in zip(prefix, f_segs))
    if len(f_segs) != len(p_segs):
        return False
    return all(_match_segment(p, f) for p, f in zip(p_segs, f_segs))


def _next_seg_kind(kind: int, ch: str) -> int:
    # 0 = "", 1 = ".", 2 = "..", 3 = valid non-dot-dot non-empty segment
    if kind == 0:
        return 1 if ch == "." else 3
    if kind == 1:
        return 2 if ch == "." else 3
    return 3


def segment_overlap(pat1: str, pat2: str) -> str | None:
    """Return a concrete valid segment matching both single-segment patterns, or None."""
    if "*" not in pat1 and "*" not in pat2:
        return pat1 if pat1 == pat2 and pat1 not in ("", ".", "..") else None
    if pat1 and pat2:
        if pat1[0] != "*" and pat2[0] != "*" and pat1[0] != pat2[0]:
            return None
        if pat1[-1] != "*" and pat2[-1] != "*" and pat1[-1] != pat2[-1]:
            return None
    n1, n2 = len(pat1), len(pat2)
    start = (0, 0, 0)
    queue: deque[tuple[tuple[int, int, int], str]] = deque([(start, "")])
    visited: set[tuple[int, int, int]] = {start}

    def enqueue(state: tuple[int, int, int], witness: str) -> None:
        if state not in visited:
            visited.add(state)
            queue.append((state, witness))

    while queue:
        (i, j, kind), witness = queue.popleft()
        if i == n1 and j == n2 and kind == 3:
            return witness

        # Epsilon transitions for '*' matching zero characters.
        if i < n1 and pat1[i] == "*":
            enqueue((i + 1, j, kind), witness)
        if j < n2 and pat2[j] == "*":
            enqueue((i, j + 1, kind), witness)

        # Single-character transitions.
        if i < n1 and j < n2:
            c1, c2 = pat1[i], pat2[j]
            if c1 != "*" and c2 != "*":
                if c1 == c2:
                    enqueue((i + 1, j + 1, _next_seg_kind(kind, c1)), witness + c1)
            elif c1 == "*" and c2 != "*":
                enqueue((i, j + 1, _next_seg_kind(kind, c2)), witness + c2)
            elif c1 != "*" and c2 == "*":
                enqueue((i + 1, j, _next_seg_kind(kind, c1)), witness + c1)
            else:
                # Both are '*': emit a concrete non-dot char 'x'.
                enqueue((i, j, _next_seg_kind(kind, "x")), witness + "x")

    return None


def _concrete_segment(pat_seg: str) -> str:
    stripped = pat_seg.replace("*", "")
    if stripped not in ("", ".", ".."):
        return stripped
    # Replace the first '*' with 'x' and drop remaining '*'.
    return pat_seg.replace("*", "x", 1).replace("*", "")


@dataclass(frozen=True)
class _ParsedPattern:
    raw: str
    segs: tuple[str, ...]
    rec: bool
    has_star: tuple[bool, ...]


def _parse_pattern(pattern: str) -> _ParsedPattern:
    parts = pattern.split("/")
    rec = parts[-1] == "**"
    segs = tuple(parts[:-1] if rec else parts)
    return _ParsedPattern(
        raw=pattern,
        segs=segs,
        rec=rec,
        has_star=tuple("*" in s for s in segs),
    )


def _parsed_patterns_overlap(p1: _ParsedPattern, p2: _ParsedPattern) -> str | None:
    a, b = p1.segs, p2.segs
    na, nb = len(a), len(b)
    if not p1.rec and not p2.rec:
        if na != nb:
            return None
        k = na
    elif p1.rec and not p2.rec:
        if nb <= na:
            return None
        k = na
    elif not p1.rec and p2.rec:
        if na <= nb:
            return None
        k = nb
    else:
        k = na if na < nb else nb

    # Fast rejection from the deepest shared segment backwards (filenames differ most often).
    ha, hb = p1.has_star, p2.has_star
    for i in range(k - 1, -1, -1):
        if not ha[i] and not hb[i] and a[i] != b[i]:
            return None

    witness: list[str] = []
    for i in range(k):
        if not ha[i] and not hb[i]:
            witness.append(a[i])
        else:
            w = segment_overlap(a[i], b[i])
            if w is None:
                return None
            witness.append(w)

    if not p1.rec and not p2.rec:
        return "/".join(witness)
    if p1.rec and not p2.rec:
        for seg2 in b[na:]:
            witness.append(_concrete_segment(seg2))
        return "/".join(witness)
    if not p1.rec and p2.rec:
        for seg1 in a[nb:]:
            witness.append(_concrete_segment(seg1))
        return "/".join(witness)

    longer = a if na >= nb else b
    for seg in longer[k:]:
        witness.append(_concrete_segment(seg))
    witness.append("file")
    return "/".join(witness)


def patterns_overlap(p1: str, p2: str) -> str | None:
    """Exact regular-language overlap check.

    Returns a concrete witness file path matching both `p1` and `p2`, or None
    if the two patterns are provably disjoint.
    """
    return _parsed_patterns_overlap(_parse_pattern(p1), _parse_pattern(p2))
