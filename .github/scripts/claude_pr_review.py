#!/usr/bin/env python3
"""Read-only PR reviewer calling the Anthropic Messages API using Python stdlib only."""
from __future__ import annotations

import hashlib
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request

MARKER = "<!-- coqui-claude-review -->"
DIFF_HASH_PREFIX = "coqui-claude-review-diff-sha256"
ORIGIN_SHA_PREFIX = "coqui-claude-review-origin-sha"
BOT_LOGIN = "github-actions[bot]"
MAX_DIFF_CHARS = 55000
MAX_CHUNKS = 6
KNOWN_AGENTS = ("claude", "codex", "gemini")
CONTRACTS_PREFIX = "coqui/packages/core/coqui_contracts/"
BUILD_FILE_PATH = "coqui/BUILD"

_CLOSING_ISSUE_RE = re.compile(
    r"\b(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?)(?:\s*:\s*|\s+)#(\d+)\b",
    re.IGNORECASE,
)
_TITLE_ISSUE_RE = re.compile(r"^\s*#(\d+)\b")
_BRANCH_ISSUE_RE = re.compile(r"^(?:lane/[^/]+|story|contracts)/(\d+)$")
_IN_REVIEW_RE = re.compile(r"^IN REVIEW (claude|codex|gemini)\b")
_CLAIM_RE = re.compile(r"^CLAIM (claude|codex|gemini)\b")
_CLEAR_CLAIM_RE = re.compile(
    r"^(?:RELEASE (claude|codex|gemini)\b|NEEDS SALIM \((claude|codex|gemini)\))"
)
_DIFF_HASH_RE = re.compile(
    rf"<!--\s*{re.escape(DIFF_HASH_PREFIX)}:\s*([0-9a-f]{{64}})\s*-->"
)
_ORIGIN_SHA_RE = re.compile(
    rf"<!--\s*{re.escape(ORIGIN_SHA_PREFIX)}:\s*([0-9a-f]{{7,64}})\s*-->"
)
_REVIEWED_COMMIT_RE = re.compile(r"^\*\*Reviewed commit:\*\*\s*`([^`]+)`\s*$", re.MULTILINE)

DIFF_EXCLUDES = [
    ":(exclude)*.lock",
    ":(exclude)*.png",
    ":(exclude)*.jpg",
    ":(exclude)*.mp3",
    ":(exclude)*.ttf",
    ":(exclude)coqui/ref/*",
    ":(exclude)historia/audio/*",
    ":(exclude)historia/libros/*",
    ":(glob,exclude)coqui/packages/core/coqui_platform/assets/elevenlabs/*.worklet.js",
    # Generated Flutter web build artifacts in retired prueba/ (#254/#373).
    # Plain :(exclude) on purpose: `*` crosses `/`, so canvaskit/chromium/ is caught too.
    # prueba/index.html and other prueba files stay reviewed.
    ":(exclude)prueba/main.dart.js",
    ":(exclude)prueba/assets/NOTICES",
    ":(exclude)prueba/canvaskit/*.js",
]

SYSTEM_PROMPT = """You are an independent, read-only code and spec reviewer for Coqui (a Flutter language-learning app).
Review ONLY the provided PR metadata and diff against these non-negotiable rules:
1. Package boundaries: one branch changes one package under coqui/; feature branches must not edit coqui_contracts (must use coqui/requests/).
2. Paid-audio lock: never change historia/cuentos/ unless explicitly authorized.
3. Danny security lock: never relax ElevenLabs allowlist/origin/rate-limit or add pet names (mi amor, nene).
4. Product rules: no honor-system / "I said it" buttons, no machine-translated lesson screens, no story screenshots reused as UI/book pictures. Showing the meaning of a single word the learner taps is allowed and is not a violation (Salim, Nov 30, #434).
5. Noche UI rules (for Flutter UI diffs): no Color(0x...), fontFamily, or raw fontSize outside coqui_ui; use directional layout (start/end, EdgeInsetsDirectional) not left/right; no red anywhere; one orange primary action per screen; no hardcoded Spanish strings in Dart code; no sample data baked in.
6. Rename/private readiness: do not introduce new hardcoded public repo/Pages URLs without a build-time override.
7. Bugs & regressions: flag logic bugs, broken edge cases, missing tests, or security issues.

Output format (concise, phone-friendly, one point per line):
- **Verdict:** APPROVE | CHANGES REQUESTED | COMMENT
- **Blockers:** bullet list (or literally "None" with no extra text if there are no blockers)
- **Warnings / Notes:** bullet list (max 5, only real issues — do not invent nitpicks; or literally "None" if none)
"""


def _git_commit_exists(ref: str) -> bool:
    if not ref:
        return False
    res = subprocess.run(
        ["git", "cat-file", "-e", f"{ref}^{{commit}}"],
        capture_output=True,
        text=True,
    )
    return res.returncode == 0


def _split_oversized_text(path: str, text: str, max_chars: int) -> list[str]:
    if len(text) <= max_chars:
        return [text]
    # Reserve space for the part header so every emitted piece stays <= max_chars.
    header_reserve = len(f"# File {path} (part 999/999)\n")
    body_limit = max(1, max_chars - header_reserve)
    pieces: list[str] = []
    buf: list[str] = []
    buf_len = 0
    for line in text.splitlines(keepends=True):
        if len(line) > body_limit:
            if buf:
                pieces.append("".join(buf))
                buf = []
                buf_len = 0
            for start in range(0, len(line), body_limit):
                pieces.append(line[start : start + body_limit])
            continue
        if buf_len + len(line) > body_limit and buf:
            pieces.append("".join(buf))
            buf = []
            buf_len = 0
        buf.append(line)
        buf_len += len(line)
    if buf:
        pieces.append("".join(buf))
    total = len(pieces)
    return [f"# File {path} (part {idx}/{total})\n{part}" for idx, part in enumerate(pieces, 1)]


def chunk_file_diffs(
    file_diffs: list[tuple[str, str]], max_chars: int = MAX_DIFF_CHARS
) -> list[tuple[list[str], str]]:
    """Pack per-file diffs into chunks <= max_chars without dropping any file."""
    chunks: list[tuple[list[str], str]] = []
    cur_files: list[str] = []
    cur_parts: list[str] = []
    cur_len = 0

    for path, diff_text in file_diffs:
        if not diff_text:
            continue
        segments = _split_oversized_text(path, diff_text, max_chars)
        for seg in segments:
            sep_len = 1 if cur_parts else 0
            if cur_parts and cur_len + sep_len + len(seg) > max_chars:
                chunks.append((cur_files, "\n".join(cur_parts)))
                cur_files = []
                cur_parts = []
                cur_len = 0
                sep_len = 0
            if path not in cur_files:
                cur_files.append(path)
            cur_parts.append(seg)
            cur_len += sep_len + len(seg)

    if cur_parts:
        chunks.append((cur_files, "\n".join(cur_parts)))
    return chunks


def get_diff_chunks(
    base_target: str, head_ref: str = "pr_head", max_chars: int = MAX_DIFF_CHARS
) -> tuple[list[tuple[list[str], str]], int]:
    """Return (chunks, total_chars) covering every non-excluded changed file."""
    rev_files_raw = subprocess.check_output(
        [
            "git",
            "diff",
            "--name-only",
            "-z",
            f"{base_target}...{head_ref}",
            "--",
            ".",
            *DIFF_EXCLUDES,
        ],
        text=True,
        errors="replace",
    )
    reviewable_files = [f for f in rev_files_raw.split("\0") if f]
    if not reviewable_files:
        return [], 0

    full_diff = subprocess.check_output(
        [
            "git",
            "diff",
            "--no-color",
            f"{base_target}...{head_ref}",
            "--",
            ".",
            *DIFF_EXCLUDES,
        ],
        text=True,
        errors="replace",
    )
    total_chars = len(full_diff)
    if total_chars <= max_chars:
        return [(reviewable_files, full_diff)], total_chars

    file_diffs: list[tuple[str, str]] = []
    for path in reviewable_files:
        file_diff = subprocess.check_output(
            [
                "git",
                "diff",
                "--no-color",
                f"{base_target}...{head_ref}",
                "--",
                path,
            ],
            text=True,
            errors="replace",
        )
        file_diffs.append((path, file_diff))
    return chunk_file_diffs(file_diffs, max_chars=max_chars), total_chars


_NONE_ITEM_RE = re.compile(
    r"^(?:"
    r"none(?:\s+found)?"
    r"|n/a"
    r"|no\s+(?:blockers|warnings|notes|warnings\s*(?:/|or)\s*notes)(?:\s+found)?"
    r")"
    r"(?:\s+(?:in|for)\s+(?:this\s+chunk|chunk\s+\d+(?:\s*(?:of|/)\s*\d+)?))?"
    r"(?:\s*\(\s*(?:(?:(?:chunk|part)\s+)?\d+\s*(?:of|/)\s*\d+|(?:in\s+)?this\s+chunk)\s*\))?$",
    re.IGNORECASE,
)


def _unwrap_outer_brackets(text: str) -> str:
    """Strip wrapping () or [] only when a single pair encloses the entire string."""
    pairs = {"(": ")", "[": "]"}
    while len(text) >= 2 and text[0] in pairs and text[-1] == pairs[text[0]]:
        open_ch, close_ch = text[0], pairs[text[0]]
        depth = 0
        encloses_all = True
        for idx, ch in enumerate(text):
            if ch == open_ch:
                depth += 1
            elif ch == close_ch:
                depth -= 1
                if depth == 0 and idx < len(text) - 1:
                    encloses_all = False
                    break
        if not encloses_all or depth != 0:
            break
        text = text[1:-1].strip()
    return text


def _is_none_item(text: str) -> bool:
    cleaned = re.sub(r"^[-*•\s]+", "", text).strip()
    cleaned = re.sub(r"(?<!\w)[*_`]+|[*_`]+(?!\w)", "", cleaned).strip()
    while cleaned:
        prev = cleaned
        if cleaned.endswith(".") and not cleaned.endswith(".."):
            cleaned = cleaned[:-1].strip()
        cleaned = _unwrap_outer_brackets(cleaned)
        cleaned = re.sub(r"(?<!\w)[*_`]+|[*_`]+(?!\w)", "", cleaned).strip()
        if cleaned == prev:
            break
    cleaned = re.sub(r"\s+", " ", cleaned)
    if not cleaned:
        return True
    return _NONE_ITEM_RE.fullmatch(cleaned) is not None


def parse_review(review_text: str) -> tuple[str, list[str], list[str]]:
    """Parse (verdict, blockers, warnings) from Claude's formatted review."""
    verdict = "UNKNOWN"
    blockers: list[str] = []
    warnings: list[str] = []
    section: str | None = None

    verdict_re = re.compile(
        r"^\s*(?:[-*•]\s*)?(?:\*\*)?Verdict(?:\*\*)?\s*:\s*(?:\*\*)?(.*)$",
        re.IGNORECASE,
    )
    blockers_re = re.compile(
        r"^\s*(?:[-*•]\s*)?(?:\*\*)?Blockers(?:\*\*)?\s*:\s*(?:\*\*)?(.*)$",
        re.IGNORECASE,
    )
    warnings_re = re.compile(
        r"^\s*(?:[-*•]\s*)?(?:\*\*)?Warnings(?:\s*/\s*Notes)?(?:\*\*)?\s*:\s*(?:\*\*)?(.*)$",
        re.IGNORECASE,
    )
    heading_re = re.compile(r"^\s*#{1,6}\s+")

    for raw_line in review_text.splitlines():
        line = raw_line.strip()
        if not line:
            continue

        m = verdict_re.match(line)
        if m:
            section = None
            val = re.sub(r"[*_`]", "", m.group(1)).strip().upper()
            if val.startswith("CHANGES REQUESTED"):
                verdict = "CHANGES REQUESTED"
            elif val.startswith("APPROVE"):
                verdict = "APPROVE"
            elif val.startswith("COMMENT"):
                verdict = "COMMENT"
            continue

        m = blockers_re.match(line)
        if m:
            section = "blockers"
            inline = m.group(1).strip().strip("*").strip()
            if inline and not _is_none_item(inline):
                blockers.append(re.sub(r"^[-*•]\s*", "", inline))
            continue

        m = warnings_re.match(line)
        if m:
            section = "warnings"
            inline = m.group(1).strip().strip("*").strip()
            if inline and not _is_none_item(inline):
                warnings.append(re.sub(r"^[-*•]\s*", "", inline))
            continue

        if heading_re.match(line):
            section = None
            continue

        if section == "blockers":
            if not _is_none_item(line):
                blockers.append(re.sub(r"^[-*•]\s*", "", line))
        elif section == "warnings":
            if not _is_none_item(line):
                warnings.append(re.sub(r"^[-*•]\s*", "", line))

    return verdict, blockers, warnings


def review_has_blockers(review_text: str) -> bool:
    verdict, blockers, _ = parse_review(review_text)
    if verdict in ("CHANGES REQUESTED", "UNKNOWN"):
        return True
    return len(blockers) > 0


def merge_chunk_reviews(reviews: list[str]) -> str:
    """Combine multiple chunk reviews into one deterministic summary."""
    if len(reviews) == 1:
        return reviews[0]

    severity = {"APPROVE": 0, "COMMENT": 1, "UNKNOWN": 2, "CHANGES REQUESTED": 3}
    worst = "APPROVE"
    all_blockers: list[str] = []
    all_warnings: list[str] = []

    for r in reviews:
        v, b, w = parse_review(r)
        if severity.get(v, 2) > severity.get(worst, 0):
            worst = v
        for item in b:
            if item not in all_blockers:
                all_blockers.append(item)
        for item in w:
            if item not in all_warnings:
                all_warnings.append(item)

    if all_blockers:
        worst = "CHANGES REQUESTED"
    elif worst == "UNKNOWN":
        worst = "CHANGES REQUESTED"
        all_blockers.append("One or more review chunks returned an unparseable verdict.")

    lines = [f"- **Verdict:** {worst}"]
    if all_blockers:
        lines.append("- **Blockers:**")
        lines.extend(f"  - {item}" for item in all_blockers)
    else:
        lines.append("- **Blockers:** None")

    if all_warnings:
        lines.append("- **Warnings / Notes:**")
        lines.extend(f"  - {item}" for item in all_warnings[:5])
    else:
        lines.append("- **Warnings / Notes:** None")

    return "\n".join(lines)


def format_chunk_header(idx: int, total_chunks: int, chunk_files: list[str]) -> str:
    if total_chunks <= 1:
        return ""
    return (
        f"Chunk {idx} of {total_chunks} (files in this chunk: {', '.join(chunk_files)})\n"
        "If this chunk has no blockers, write `- **Blockers:** None` "
        "(literally `None`, with no extra commentary or chunk explanation).\n\n"
    )


def call_claude(api_key: str, model: str, user_prompt: str) -> str:
    payload = {
        "model": model,
        "max_tokens": 4096,
        "output_config": {"effort": "medium"},
        "system": SYSTEM_PROMPT,
        "messages": [{"role": "user", "content": user_prompt}],
    }
    req = urllib.request.Request(
        "https://api.anthropic.com/v1/messages",
        data=json.dumps(payload).encode("utf-8"),
        headers={
            "x-api-key": api_key,
            "anthropic-version": "2023-06-01",
            "content-type": "application/json",
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=120) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    parts = [b["text"] for b in data.get("content", []) if b.get("type") == "text"]
    return "\n".join(parts).strip()


def gh_request(url: str, token: str, method: str = "GET", body: dict | None = None):
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(
        url,
        data=data,
        headers={
            "Authorization": f"Bearer {token}",
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
            "Content-Type": "application/json",
        },
        method=method,
    )
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode("utf-8"))


def extract_linked_issue_numbers(
    pr_title: str,
    pr_body: str,
    head_ref: str = "",
    repo: str = "",
) -> list[int]:
    """Extract linked board issue numbers in priority order (closing keywords, title, branch)."""
    found: list[int] = []

    def _add(raw_num: str) -> None:
        num = int(raw_num)
        if num > 0 and num not in found:
            found.append(num)

    for match in _CLOSING_ISSUE_RE.finditer(pr_body or ""):
        _add(match.group(1))

    if repo:
        repo_closing_re = re.compile(
            rf"\b(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?)(?:\s*:\s*|\s+){re.escape(repo)}#(\d+)\b",
            re.IGNORECASE,
        )
        for match in repo_closing_re.finditer(pr_body or ""):
            _add(match.group(1))

    title_match = _TITLE_ISSUE_RE.match(pr_title or "")
    if title_match:
        _add(title_match.group(1))

    branch_match = _BRANCH_ISSUE_RE.match((head_ref or "").strip())
    if branch_match:
        _add(branch_match.group(1))

    return found


def detect_agent_from_labels(labels: list[str]) -> str | None:
    """Return the single specific agent:<name> label if unambiguous (ignoring agent:any)."""
    matched: set[str] = set()
    for raw in labels:
        name = (raw or "").strip().lower()
        if name.startswith("agent:"):
            agent = name[len("agent:") :]
            if agent in KNOWN_AGENTS:
                matched.add(agent)
    if len(matched) == 1:
        return next(iter(matched))
    return None


def detect_issue_agent(
    labels: list[str],
    comments: list[dict],
    trusted_logins: set[str],
    pr_number: str = "",
) -> tuple[str | None, str]:
    """Determine which agent owns a board issue from trusted board comments, then labels."""
    sorted_comments = sorted(
        comments,
        key=lambda c: (str(c.get("created_at") or ""), int(c.get("id") or 0)),
    )
    pr_marker = f"PR #{pr_number}" if pr_number else ""
    pr_matched_agent: str | None = None
    active_agent: str | None = None
    active_reason = ""

    for comment in sorted_comments:
        login = ((comment.get("user") or {}).get("login") or "").strip()
        if login not in trusted_logins:
            continue
        body = (comment.get("body") or "").strip()
        if not body:
            continue
        first_line = body.splitlines()[0].strip()

        m = _IN_REVIEW_RE.match(first_line)
        if m:
            agent = m.group(1)
            active_agent = agent
            active_reason = f"IN REVIEW {agent}"
            if pr_marker and re.search(rf"\b{re.escape(pr_marker)}\b", body):
                pr_matched_agent = agent
            continue

        m = _CLAIM_RE.match(first_line)
        if m:
            agent = m.group(1)
            active_agent = agent
            active_reason = f"CLAIM {agent}"
            continue

        clear_match = _CLEAR_CLAIM_RE.match(first_line)
        if clear_match:
            cleared_agent = clear_match.group(1) or clear_match.group(2)
            if active_agent is None or active_agent == cleared_agent:
                active_agent = None
                active_reason = ""
            if pr_matched_agent == cleared_agent:
                pr_matched_agent = None

    if pr_matched_agent:
        return pr_matched_agent, f"IN REVIEW {pr_matched_agent} for {pr_marker}"
    if active_agent:
        return active_agent, active_reason

    label_agent = detect_agent_from_labels(labels)
    if label_agent:
        return label_agent, f"label agent:{label_agent}"

    return None, "no agent signal"


def fetch_issue_comments(repo: str, issue_number: int, token: str) -> list[dict]:
    """Fetch all comments on a GitHub issue with pagination."""
    all_comments: list[dict] = []
    page = 1
    while True:
        url = (
            f"https://api.github.com/repos/{repo}/issues/{issue_number}/comments"
            f"?per_page=100&page={page}"
        )
        batch = gh_request(url, token)
        if not batch:
            break
        all_comments.extend(batch)
        if len(batch) < 100:
            break
        page += 1
    return all_comments


def detect_pr_author_agent(
    *,
    repo: str,
    pr_number: str,
    pr_title: str,
    pr_body: str,
    head_ref: str,
    pr_labels: list[str],
    gh_token: str,
    issue_fetcher=None,
    comments_fetcher=None,
) -> tuple[str | None, str]:
    """Resolve the verified authoring agent (claude/codex/gemini), or None on ambiguity/error."""
    pr_agent = detect_agent_from_labels(pr_labels)
    if pr_agent in KNOWN_AGENTS:
        return pr_agent, f"PR label agent:{pr_agent}"

    issue_nums = extract_linked_issue_numbers(
        pr_title=pr_title,
        pr_body=pr_body,
        head_ref=head_ref,
        repo=repo,
    )
    if not issue_nums:
        return None, "no linked issue or agent:* PR label (fail-open)"

    repo_owner = repo.split("/", 1)[0]
    trusted_logins = {repo_owner}
    get_issue = issue_fetcher or (
        lambda num: gh_request(f"https://api.github.com/repos/{repo}/issues/{num}", gh_token)
    )
    get_comments = comments_fetcher or (
        lambda num: fetch_issue_comments(repo, num, gh_token)
    )

    resolved: list[tuple[int, str | None, str]] = []
    for num in issue_nums:
        try:
            issue_data = get_issue(num)
        except urllib.error.HTTPError as e:
            code = e.code
            e.close()
            if code == 404:
                continue
            print(
                f"Warning: failed to read linked issue #{num} (HTTP {code}); failing open.",
                file=sys.stderr,
            )
            return None, f"failed to inspect linked issue #{num} (HTTP {code})"
        except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as e:
            print(
                f"Warning: failed to read linked issue #{num} ({e}); failing open.",
                file=sys.stderr,
            )
            return None, f"failed to inspect linked issue #{num}"

        if not isinstance(issue_data, dict) or "pull_request" in issue_data:
            continue

        issue_labels = [
            lbl.get("name", "")
            for lbl in (issue_data.get("labels") or [])
            if isinstance(lbl, dict)
        ]
        try:
            comments = get_comments(num)
        except (
            urllib.error.HTTPError,
            urllib.error.URLError,
            TimeoutError,
            json.JSONDecodeError,
        ) as e:
            if isinstance(e, urllib.error.HTTPError):
                e.close()
            print(
                f"Warning: failed to read comments for linked issue #{num} ({e}); failing open.",
                file=sys.stderr,
            )
            return None, f"failed to read comments for linked issue #{num}"

        agent, reason = detect_issue_agent(
            labels=issue_labels,
            comments=comments,
            trusted_logins=trusted_logins,
            pr_number=pr_number,
        )
        resolved.append((num, agent, reason))

    if not resolved:
        return None, "no valid linked board issues found (fail-open)"

    agents = {agent for _, agent, _ in resolved}
    if len(agents) == 1:
        sole_agent = next(iter(agents))
        if sole_agent in KNOWN_AGENTS:
            details = ", ".join(f"issue #{num} ({reason})" for num, _, reason in resolved)
            return sole_agent, details

    summary = ", ".join(
        f"issue #{num} ({agent or 'unknown'}: {reason})" for num, agent, reason in resolved
    )
    return None, summary


def is_build_bump_only(head_ref: str, changed_files: list[str]) -> bool:
    """Return True only for publish/build-* branches whose diff touches solely coqui/BUILD."""
    return (head_ref or "").strip().startswith("publish/build-") and changed_files == [
        BUILD_FILE_PATH
    ]


def should_skip_claude_review(
    *,
    event_name: str,
    repo: str,
    pr_number: str,
    pr_title: str,
    pr_body: str,
    head_ref: str,
    pr_labels: list[str],
    changed_files: list[str],
    gh_token: str,
    skip_codex_prs: bool = True,
    issue_fetcher=None,
    comments_fetcher=None,
) -> tuple[bool, str, str]:
    """Return (skip, category, detail) for Claude API PR review gating.

    Never skips on manual workflow_dispatch.
    Skips:
      - publish/build-* PRs that modify only coqui/BUILD
      - verified Claude-authored PRs (self-review guard)
      - verified Codex-authored PRs (covered by Gemini API) unless coqui_contracts is touched
        or skip_codex_prs is False.
    """
    if event_name == "workflow_dispatch":
        return False, "run", "manual workflow_dispatch always runs"

    if is_build_bump_only(head_ref, changed_files):
        return (
            True,
            "build-bump",
            f"branch `{head_ref}` only bumps `{BUILD_FILE_PATH}`",
        )

    agent, reason = detect_pr_author_agent(
        repo=repo,
        pr_number=pr_number,
        pr_title=pr_title,
        pr_body=pr_body,
        head_ref=head_ref,
        pr_labels=pr_labels,
        gh_token=gh_token,
        issue_fetcher=issue_fetcher,
        comments_fetcher=comments_fetcher,
    )
    if agent == "claude":
        return True, "self-review", reason
    if agent == "codex" and skip_codex_prs:
        if any(p.startswith(CONTRACTS_PREFIX) for p in changed_files):
            return (
                False,
                "run",
                f"Codex-authored ({reason}) touches {CONTRACTS_PREFIX}; keeping Claude API review",
            )
        return True, "codex-covered-by-gemini", reason
    if agent in KNOWN_AGENTS:
        return False, "run", f"{agent}-authored ({reason})"
    return False, "run", reason


def compute_review_fingerprint(
    *,
    model: str,
    system_prompt: str,
    changed_files: list[str],
    chunks: list[tuple[list[str], str]],
) -> str:
    """Compute a deterministic SHA-256 fingerprint of everything Claude reviews."""
    payload = json.dumps(
        {
            "v": 1,
            "model": model,
            "system_prompt": system_prompt,
            "changed_files": changed_files,
            "chunks": [[files, diff_text] for files, diff_text in chunks],
        },
        separators=(",", ":"),
        ensure_ascii=False,
    ).encode("utf-8")
    return hashlib.sha256(payload).hexdigest()


def _extract_review_body_from_comment(comment_body: str) -> str:
    """Extract the Verdict/Blockers/Warnings body from an existing bot review comment."""
    m = _REVIEWED_COMMIT_RE.search(comment_body or "")
    if not m:
        return ""
    tail = (comment_body or "")[m.end() :]
    lines = tail.splitlines()
    # Drop leading blank lines and any prior cache-reuse blockquote banner.
    cleaned: list[str] = []
    started = False
    for line in lines:
        stripped = line.strip()
        if not started:
            if not stripped:
                continue
            if stripped.startswith("> _Cached:"):
                continue
            started = True
        cleaned.append(line)
    return "\n".join(cleaned).strip()


def match_cached_passing_review(
    comment_body: str, expected_diff_sha256: str
) -> tuple[str, str, str] | None:
    """Return (review_body, origin_sha, prev_reviewed_sha) if comment is a matching passing cache."""
    if not comment_body or not expected_diff_sha256:
        return None
    hash_match = _DIFF_HASH_RE.search(comment_body)
    if not hash_match or hash_match.group(1) != expected_diff_sha256:
        return None
    review_body = _extract_review_body_from_comment(comment_body)
    if not review_body or review_has_blockers(review_body):
        return None
    prev_commit_match = _REVIEWED_COMMIT_RE.search(comment_body)
    prev_sha = prev_commit_match.group(1).strip() if prev_commit_match else ""
    origin_match = _ORIGIN_SHA_RE.search(comment_body)
    origin_sha = origin_match.group(1).strip() if origin_match else prev_sha
    return review_body, origin_sha, prev_sha


def _parse_pr_labels_env(raw: str) -> list[str]:
    if not raw or not raw.strip():
        return []
    try:
        parsed = json.loads(raw)
    except json.JSONDecodeError:
        return []
    if not isinstance(parsed, list):
        return []
    return [str(item) for item in parsed if isinstance(item, str)]


def _parse_bool_env(raw: str | None, *, default: bool) -> bool:
    if raw is None or not raw.strip():
        return default
    val = raw.strip().lower()
    if val in ("1", "true", "yes", "on"):
        return True
    if val in ("0", "false", "no", "off"):
        return False
    return default


def _write_step_summary(markdown: str) -> None:
    summary_path = os.environ.get("GITHUB_STEP_SUMMARY", "").strip()
    if not summary_path:
        return
    try:
        with open(summary_path, "a", encoding="utf-8") as fh:
            fh.write(markdown.rstrip() + "\n")
    except OSError:
        pass


def find_existing_comment(repo: str, pr_number: str, token: str) -> dict | None:
    """Return the existing github-actions[bot] review comment dict, or None."""
    page = 1
    while True:
        comments_url = (
            f"https://api.github.com/repos/{repo}/issues/{pr_number}/comments"
            f"?per_page=100&page={page}"
        )
        comments = gh_request(comments_url, token)
        if not comments:
            break
        for c in comments:
            author = (c.get("user") or {}).get("login")
            if author == BOT_LOGIN and MARKER in (c.get("body") or ""):
                return c
        if len(comments) < 100:
            break
        page += 1
    return None


def format_comment_body(
    body: str,
    *,
    model_name: str,
    head_sha: str = "",
    diff_sha256: str = "",
    origin_sha: str = "",
    cached: bool = False,
) -> str:
    meta_lines = [MARKER]
    if diff_sha256:
        meta_lines.append(f"<!-- {DIFF_HASH_PREFIX}: {diff_sha256} -->")
    if origin_sha:
        meta_lines.append(f"<!-- {ORIGIN_SHA_PREFIX}: {origin_sha} -->")
    meta_block = "\n".join(meta_lines)
    commit_line = f"**Reviewed commit:** `{head_sha}`\n\n" if head_sha else "\n"
    cache_line = ""
    if cached:
        origin_ref = f" (commit `{origin_sha[:12]}`)" if origin_sha else ""
        cache_line = (
            f"> _Cached: PR diff is unchanged since prior passing review{origin_ref}; "
            "reused without billing Claude API._\n\n"
        )
    return (
        f"{meta_block}\n"
        f"### Claude API Independent Review (`{model_name}`)\n"
        f"{commit_line}{cache_line}{body}"
    )


def upsert_comment(
    repo: str,
    pr_number: str,
    token: str,
    body: str,
    head_sha: str = "",
    *,
    diff_sha256: str = "",
    origin_sha: str = "",
    cached: bool = False,
    existing_comment: dict | None = None,
    existing_checked: bool = False,
) -> None:
    existing = (
        existing_comment
        if existing_checked
        else find_existing_comment(repo, pr_number, token)
    )
    existing_id = existing["id"] if existing else None

    model_name = os.environ.get("CLAUDE_MODEL") or "claude-opus-5-5"
    full_body = format_comment_body(
        body,
        model_name=model_name,
        head_sha=head_sha,
        diff_sha256=diff_sha256,
        origin_sha=origin_sha,
        cached=cached,
    )
    if existing_id:
        patch_url = f"https://api.github.com/repos/{repo}/issues/comments/{existing_id}"
        gh_request(patch_url, token, method="PATCH", body={"body": full_body})
    else:
        post_url = f"https://api.github.com/repos/{repo}/issues/{pr_number}/comments"
        gh_request(post_url, token, method="POST", body={"body": full_body})


def main() -> int:
    api_key = os.environ.get("ANTHROPIC_API_KEY", "").strip()
    if not api_key:
        msg = "ANTHROPIC_API_KEY secret is not configured yet; skipping Claude API review."
        print(msg)
        _write_step_summary(f"### Claude API Review Skipped\n\n- **Not a review pass:** {msg}")
        return 0

    gh_token = os.environ["GITHUB_TOKEN"]
    repo = os.environ["GITHUB_REPOSITORY"]
    pr_number = os.environ["PR_NUMBER"].strip()
    if not pr_number.isdigit():
        print(f"Invalid PR_NUMBER: {pr_number!r}", file=sys.stderr)
        return 1

    event_name = (os.environ.get("GITHUB_EVENT_NAME") or "").strip()
    base_ref = (os.environ.get("PR_BASE_REF") or os.environ.get("BASE_REF") or "").strip()
    base_sha = (os.environ.get("PR_BASE_SHA") or os.environ.get("BASE_SHA") or "").strip()
    expected_head_sha = (os.environ.get("PR_HEAD_SHA") or os.environ.get("HEAD_SHA") or "").strip()
    head_ref_name = (os.environ.get("PR_HEAD_REF") or "").strip()
    pr_title = os.environ.get("PR_TITLE", "")
    raw_pr_body = os.environ.get("PR_BODY", "")
    pr_body = raw_pr_body[:4000]
    pr_labels = _parse_pr_labels_env(os.environ.get("PR_LABELS", ""))
    skip_codex_prs = _parse_bool_env(os.environ.get("CLAUDE_SKIP_CODEX_PRS"), default=True)
    model = os.environ.get("CLAUDE_MODEL") or "claude-opus-5-5"

    if event_name == "workflow_dispatch" or (not base_ref and not base_sha):
        pr_url = f"https://api.github.com/repos/{repo}/pulls/{pr_number}"
        pr_data = gh_request(pr_url, gh_token)
        head_repo = ((pr_data.get("head") or {}).get("repo") or {}).get("full_name")
        if head_repo != repo:
            print(
                f"Skipping fork PR #{pr_number} (head.repo.full_name={head_repo!r} != {repo!r}).",
                file=sys.stderr,
            )
            return 1
        base_ref = (pr_data.get("base") or {}).get("ref", "")
        base_sha = (pr_data.get("base") or {}).get("sha", "")
        if not expected_head_sha:
            expected_head_sha = (pr_data.get("head") or {}).get("sha", "")
        if not head_ref_name:
            head_ref_name = (pr_data.get("head") or {}).get("ref", "")
        if not base_ref and not base_sha:
            print(f"Missing base ref for PR #{pr_number}.", file=sys.stderr)
            return 1
        if not pr_title:
            pr_title = pr_data.get("title") or ""
        if not raw_pr_body:
            raw_pr_body = pr_data.get("body") or ""
            pr_body = raw_pr_body[:4000]
        if not pr_labels:
            pr_labels = [
                lbl.get("name", "")
                for lbl in (pr_data.get("labels") or [])
                if isinstance(lbl, dict) and lbl.get("name")
            ]

    # Never rely on checked-out HEAD for PR code; always diff against fetched pull/<n>/head.
    if not _git_commit_exists("pr_head") or (
        expected_head_sha and not _git_commit_exists(expected_head_sha)
    ):
        subprocess.run(
            ["git", "fetch", "--no-tags", "--force", "origin", f"pull/{pr_number}/head:pr_head"],
            check=True,
        )

    head_ref = expected_head_sha if _git_commit_exists(expected_head_sha) else "pr_head"
    head_sha = subprocess.check_output(["git", "rev-parse", head_ref], text=True).strip()

    if base_sha and _git_commit_exists(base_sha):
        base_target = base_sha
    else:
        if not base_ref:
            print(f"Missing base ref for PR #{pr_number}.", file=sys.stderr)
            return 1
        subprocess.run(
            [
                "git",
                "fetch",
                "--no-tags",
                "origin",
                f"+refs/heads/{base_ref}:refs/remotes/origin/{base_ref}",
            ],
            check=True,
        )
        base_target = (
            base_sha if (base_sha and _git_commit_exists(base_sha)) else f"origin/{base_ref}"
        )

    changed_files_raw = subprocess.check_output(
        ["git", "diff", "--name-only", "-z", f"{base_target}...{head_ref}"],
        text=True,
        errors="replace",
    )
    changed_files_list = [f for f in changed_files_raw.split("\0") if f]
    if not changed_files_list:
        print("No changed files to review.")
        return 0
    changed_files = "\n".join(changed_files_list)

    skip, skip_cat, skip_reason = should_skip_claude_review(
        event_name=event_name,
        repo=repo,
        pr_number=pr_number,
        pr_title=pr_title,
        pr_body=raw_pr_body,
        head_ref=head_ref_name,
        pr_labels=pr_labels,
        changed_files=changed_files_list,
        gh_token=gh_token,
        skip_codex_prs=skip_codex_prs,
    )
    if skip:
        if skip_cat == "self-review":
            msg = (
                f"PR #{pr_number} is Claude-authored ({skip_reason}); "
                "skipping Claude API review to avoid self-review and save API spend."
            )
            summary = (
                "### Claude API Review Skipped (Self-Review Guard)\n\n"
                f"- **Not a review pass:** {msg}\n"
                "- Cross-company review from **Gemini API** or **Codex** is still required on `HEAD`."
            )
        elif skip_cat == "codex-covered-by-gemini":
            msg = (
                f"PR #{pr_number} is Codex-authored ({skip_reason}); "
                "skipping Claude API review because Gemini API covers Codex PRs "
                "(set `CLAUDE_SKIP_CODEX_PRS=false` or run `workflow_dispatch` to force Claude)."
            )
            summary = (
                "### Claude API Review Skipped (Covered by Gemini API)\n\n"
                f"- **Not a review pass:** {msg}\n"
                "- Cross-company review from **Gemini API** is required on `HEAD`."
            )
        else:
            msg = f"PR #{pr_number} skipped ({skip_reason}); skipping Claude API review."
            summary = (
                "### Claude API Review Skipped (Build Bump)\n\n"
                f"- **Not a review pass:** {msg}"
            )
        print(msg)
        _write_step_summary(summary)
        return 0
    print(f"Running Claude API review for PR #{pr_number} ({skip_reason}).")

    chunks, total_chars = get_diff_chunks(base_target, head_ref=head_ref)
    if len(chunks) > MAX_CHUNKS:
        review = (
            "- **Verdict:** CHANGES REQUESTED\n"
            "- **Blockers:**\n"
            f"  - Diff size ({total_chars:,} chars across {len(chunks)} chunks) exceeds the "
            f"{MAX_CHUNKS}-chunk review limit ({MAX_CHUNKS * MAX_DIFF_CHARS:,} chars). "
            "Split this PR into smaller changes so every file can be reviewed.\n"
            "- **Warnings / Notes:** None"
        )
        upsert_comment(repo, pr_number, gh_token, review, head_sha=head_sha)
        print("Diff exceeded reviewable chunk limit; posted blocking comment.", file=sys.stderr)
        return 1

    diff_sha256 = compute_review_fingerprint(
        model=model,
        system_prompt=SYSTEM_PROMPT,
        changed_files=changed_files_list,
        chunks=chunks,
    )

    existing_comment = None
    existing_checked = False
    try:
        existing_comment = find_existing_comment(repo, pr_number, gh_token)
        existing_checked = True
    except (
        urllib.error.HTTPError,
        urllib.error.URLError,
        TimeoutError,
        json.JSONDecodeError,
    ) as e:
        if isinstance(e, urllib.error.HTTPError):
            e.close()
        print(
            f"Warning: failed to read existing review comment ({e}); proceeding with fresh review.",
            file=sys.stderr,
        )

    if event_name != "workflow_dispatch" and existing_comment:
        cached = match_cached_passing_review(existing_comment.get("body") or "", diff_sha256)
        if cached is not None:
            cached_body, origin_sha, prev_sha = cached
            if prev_sha != head_sha:
                upsert_comment(
                    repo,
                    pr_number,
                    gh_token,
                    cached_body,
                    head_sha=head_sha,
                    diff_sha256=diff_sha256,
                    origin_sha=origin_sha,
                    cached=True,
                    existing_comment=existing_comment,
                    existing_checked=True,
                )
            msg = (
                f"PR #{pr_number} diff unchanged (sha256={diff_sha256[:12]}) since prior passing "
                f"Claude review (origin={origin_sha[:12]}); updated Reviewed commit to {head_sha} "
                "without calling Anthropic API."
            )
            print(msg)
            _write_step_summary(f"### Claude API Review Cached\n\n- {msg}")
            return 0

    chunk_reviews: list[str] = []
    if not chunks:
        # Only excluded binary/ref assets changed; still review changed file list against rules.
        prompt = (
            f"PR #{pr_number}: {pr_title}\n\n"
            f"Description:\n{pr_body}\n\n"
            f"Changed files:\n{changed_files}\n\n"
            "Diff:\n--- BEGIN DIFF ---\n"
            "(All changed files matched binary/reference exclusions; review file paths and PR metadata.)\n"
            "--- END DIFF ---"
        )
        try:
            chunk_reviews.append(call_claude(api_key, model, prompt))
        except urllib.error.HTTPError as e:
            err = e.read().decode("utf-8", errors="replace")
            print(f"Claude API HTTP {e.code}: {err}", file=sys.stderr)
            return 1
    else:
        total_chunks = len(chunks)
        for idx, (chunk_files, diff_text) in enumerate(chunks, 1):
            chunk_header = format_chunk_header(idx, total_chunks, chunk_files)
            prompt = (
                f"PR #{pr_number}: {pr_title}\n\n"
                f"Description:\n{pr_body}\n\n"
                f"Changed files:\n{changed_files}\n\n"
                f"{chunk_header}"
                f"Diff:\n--- BEGIN DIFF ---\n{diff_text}\n--- END DIFF ---"
            )
            try:
                chunk_reviews.append(call_claude(api_key, model, prompt))
            except urllib.error.HTTPError as e:
                err = e.read().decode("utf-8", errors="replace")
                print(f"Claude API HTTP {e.code}: {err}", file=sys.stderr)
                return 1

    review = merge_chunk_reviews(chunk_reviews)
    upsert_comment(
        repo,
        pr_number,
        gh_token,
        review,
        head_sha=head_sha,
        diff_sha256=diff_sha256,
        origin_sha=head_sha,
        cached=False,
        existing_comment=existing_comment,
        existing_checked=existing_checked,
    )
    print(f"Posted/updated Claude API PR review comment for commit {head_sha}.")

    if review_has_blockers(review):
        print("Claude API review requested changes or reported blockers; failing check.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
