#!/usr/bin/env python3
"""Read-only PR reviewer calling the Gemini Interactions REST API (Python stdlib only).

Option B author filtering: skips Gemini-authored PRs on pull_request events to avoid
self-review and save API spend, while reviewing Claude-, Codex-, and unattributed PRs.
Manual workflow_dispatch runs always execute regardless of PR authorship.
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request
from pathlib import Path

_SCRIPT_DIR = str(Path(__file__).resolve().parent)
if _SCRIPT_DIR not in sys.path:
    sys.path.insert(0, _SCRIPT_DIR)

import claude_pr_review as cpr  # noqa: E402

MARKER = "<!-- coqui-gemini-review -->"
DEFAULT_MODEL = "gemini-4-neon"
DEFAULT_THINKING_LEVEL = "medium"
GEMINI_API_URL = "https://generativelanguage.googleapis.com/v1beta/interactions"
GEMINI_API_REVISION = "2026-05-20"
KNOWN_AGENTS = ("claude", "codex", "gemini")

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
        batch = cpr.gh_request(url, token)
        if not batch:
            break
        all_comments.extend(batch)
        if len(batch) < 100:
            break
        page += 1
    return all_comments


def should_skip_for_self_review(
    *,
    event_name: str,
    repo: str,
    pr_number: str,
    pr_title: str,
    pr_body: str,
    head_ref: str,
    pr_labels: list[str],
    gh_token: str,
    issue_fetcher=None,
    comments_fetcher=None,
) -> tuple[bool, str]:
    """Option B gate: skip Gemini API review only when PR is verified Gemini-authored."""
    if event_name == "workflow_dispatch":
        return False, "manual workflow_dispatch always runs"

    pr_agent = detect_agent_from_labels(pr_labels)
    if pr_agent == "gemini":
        return True, "PR label agent:gemini"
    if pr_agent in ("claude", "codex"):
        return False, f"PR label agent:{pr_agent}"

    issue_nums = extract_linked_issue_numbers(
        pr_title=pr_title,
        pr_body=pr_body,
        head_ref=head_ref,
        repo=repo,
    )
    if not issue_nums:
        return False, "no linked issue or agent:* PR label (fail-open)"

    repo_owner = repo.split("/", 1)[0]
    trusted_logins = {repo_owner}
    get_issue = issue_fetcher or (
        lambda num: cpr.gh_request(f"https://api.github.com/repos/{repo}/issues/{num}", gh_token)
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
            return False, f"failed to inspect linked issue #{num} (HTTP {code})"
        except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as e:
            print(
                f"Warning: failed to read linked issue #{num} ({e}); failing open.",
                file=sys.stderr,
            )
            return False, f"failed to inspect linked issue #{num}"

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
            return False, f"failed to read comments for linked issue #{num}"

        agent, reason = detect_issue_agent(
            labels=issue_labels,
            comments=comments,
            trusted_logins=trusted_logins,
            pr_number=pr_number,
        )
        resolved.append((num, agent, reason))

    if not resolved:
        return False, "no valid linked board issues found (fail-open)"

    if all(agent == "gemini" for _, agent, _ in resolved):
        details = ", ".join(f"issue #{num} ({reason})" for num, _, reason in resolved)
        return True, details

    summary = ", ".join(
        f"issue #{num} ({agent or 'unknown'}: {reason})" for num, agent, reason in resolved
    )
    return False, summary


def _write_step_summary(markdown: str) -> None:
    summary_path = os.environ.get("GITHUB_STEP_SUMMARY", "").strip()
    if not summary_path:
        return
    try:
        with open(summary_path, "a", encoding="utf-8") as fh:
            fh.write(markdown.rstrip() + "\n")
    except OSError:
        pass


def extract_interaction_text(data: dict) -> str:
    """Extract model output text from a Gemini Interactions API response."""
    status = str(data.get("status") or "").lower()
    errors = data.get("errors")
    if status == "incomplete":
        raise RuntimeError(
            "Gemini interaction returned status='incomplete' (likely hit max_output_tokens "
            f"with thinking enabled; errors={errors!r})."
        )
    if status in ("failed", "cancelled") or errors:
        raise RuntimeError(
            f"Gemini interaction did not complete cleanly (status={status!r}, errors={errors!r})."
        )

    parts: list[str] = []
    steps = data.get("steps")
    if isinstance(steps, list):
        for step in steps:
            if not isinstance(step, dict) or step.get("type") != "model_output":
                continue
            for block in step.get("content") or []:
                if isinstance(block, dict) and block.get("type") == "text":
                    text = block.get("text")
                    if isinstance(text, str) and text:
                        parts.append(text)
    elif isinstance(data.get("outputs"), list):
        for block in data["outputs"]:
            if isinstance(block, dict) and block.get("type") == "text":
                text = block.get("text")
                if isinstance(text, str) and text:
                    parts.append(text)

    result = "\n".join(parts).strip()
    if not result:
        raise RuntimeError(f"Gemini interaction returned no text output (status={status!r}).")
    return result


def call_gemini(
    api_key: str,
    model: str,
    user_prompt: str,
    thinking_level: str = DEFAULT_THINKING_LEVEL,
) -> str:
    gen_config: dict[str, object] = {"max_output_tokens": 16384}
    if thinking_level and thinking_level.lower() != "default":
        gen_config["thinking_level"] = thinking_level

    payload = {
        "model": model,
        "system_instruction": cpr.SYSTEM_PROMPT,
        "input": user_prompt,
        "store": False,
        "generation_config": gen_config,
    }
    req = urllib.request.Request(
        GEMINI_API_URL,
        data=json.dumps(payload).encode("utf-8"),
        headers={
            "x-goog-api-key": api_key,
            "Content-Type": "application/json",
            "Api-Revision": GEMINI_API_REVISION,
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=180) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    return extract_interaction_text(data)


def upsert_comment(
    repo: str,
    pr_number: str,
    token: str,
    body: str,
    head_sha: str = "",
    model_name: str = "",
) -> None:
    existing_id = None
    page = 1
    while True:
        comments_url = (
            f"https://api.github.com/repos/{repo}/issues/{pr_number}/comments"
            f"?per_page=100&page={page}"
        )
        comments = cpr.gh_request(comments_url, token)
        if not comments:
            break
        for c in comments:
            author = (c.get("user") or {}).get("login")
            if author == cpr.BOT_LOGIN and MARKER in (c.get("body") or ""):
                existing_id = c["id"]
                break
        if existing_id or len(comments) < 100:
            break
        page += 1

    resolved_model = (
        model_name or os.environ.get("GEMINI_MODEL", "").strip() or DEFAULT_MODEL
    )
    commit_line = f"**Reviewed commit:** `{head_sha}`\n\n" if head_sha else "\n"
    full_body = f"{MARKER}\n### Gemini API Independent Review (`{resolved_model}`)\n{commit_line}{body}"
    if existing_id:
        patch_url = f"https://api.github.com/repos/{repo}/issues/comments/{existing_id}"
        cpr.gh_request(patch_url, token, method="PATCH", body={"body": full_body})
    else:
        post_url = f"https://api.github.com/repos/{repo}/issues/{pr_number}/comments"
        cpr.gh_request(post_url, token, method="POST", body={"body": full_body})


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


def main() -> int:
    api_key = os.environ.get("GEMINI_API_KEY", "").strip()
    if not api_key:
        msg = "GEMINI_API_KEY secret is not configured yet; skipping Gemini API review."
        print(msg)
        _write_step_summary(f"### Gemini API Review Skipped\n\n- **Not a review pass:** {msg}")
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
    model = os.environ.get("GEMINI_MODEL", "").strip() or DEFAULT_MODEL
    thinking_level = os.environ.get("GEMINI_THINKING_LEVEL", DEFAULT_THINKING_LEVEL).strip()

    if event_name == "workflow_dispatch" or (not base_ref and not base_sha):
        pr_url = f"https://api.github.com/repos/{repo}/pulls/{pr_number}"
        pr_data = cpr.gh_request(pr_url, gh_token)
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

    skip, skip_reason = should_skip_for_self_review(
        event_name=event_name,
        repo=repo,
        pr_number=pr_number,
        pr_title=pr_title,
        pr_body=raw_pr_body,
        head_ref=head_ref_name,
        pr_labels=pr_labels,
        gh_token=gh_token,
    )
    if skip:
        msg = (
            f"PR #{pr_number} is Gemini-authored ({skip_reason}); "
            "skipping Gemini API review to avoid self-review and save API spend."
        )
        print(msg)
        _write_step_summary(
            "### Gemini API Review Skipped (Self-Review Guard)\n\n"
            f"- **Not a review pass:** {msg}\n"
            "- Cross-company review from **Claude API** and **Codex** is still required on `HEAD`."
        )
        return 0
    print(f"Running Gemini API review for PR #{pr_number} ({skip_reason}).")

    # Never rely on checked-out HEAD for PR code; always diff against fetched pull/<n>/head.
    if not cpr._git_commit_exists("pr_head") or (
        expected_head_sha and not cpr._git_commit_exists(expected_head_sha)
    ):
        subprocess.run(
            ["git", "fetch", "--no-tags", "--force", "origin", f"pull/{pr_number}/head:pr_head"],
            check=True,
        )

    head_ref = expected_head_sha if cpr._git_commit_exists(expected_head_sha) else "pr_head"
    head_sha = subprocess.check_output(["git", "rev-parse", head_ref], text=True).strip()

    if base_sha and cpr._git_commit_exists(base_sha):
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
            base_sha if (base_sha and cpr._git_commit_exists(base_sha)) else f"origin/{base_ref}"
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

    chunks, total_chars = cpr.get_diff_chunks(base_target, head_ref=head_ref)
    if len(chunks) > cpr.MAX_CHUNKS:
        review = (
            "- **Verdict:** CHANGES REQUESTED\n"
            "- **Blockers:**\n"
            f"  - Diff size ({total_chars:,} chars across {len(chunks)} chunks) exceeds the "
            f"{cpr.MAX_CHUNKS}-chunk review limit ({cpr.MAX_CHUNKS * cpr.MAX_DIFF_CHARS:,} chars). "
            "Split this PR into smaller changes so every file can be reviewed.\n"
            "- **Warnings / Notes:** None"
        )
        upsert_comment(repo, pr_number, gh_token, review, head_sha=head_sha, model_name=model)
        print("Diff exceeded reviewable chunk limit; posted blocking comment.", file=sys.stderr)
        return 1

    chunk_reviews: list[str] = []
    if not chunks:
        prompt = (
            f"PR #{pr_number}: {pr_title}\n\n"
            f"Description:\n{pr_body}\n\n"
            f"Changed files:\n{changed_files}\n\n"
            "Diff:\n--- BEGIN DIFF ---\n"
            "(All changed files matched binary/reference exclusions; review file paths and PR metadata.)\n"
            "--- END DIFF ---"
        )
        try:
            chunk_reviews.append(call_gemini(api_key, model, prompt, thinking_level=thinking_level))
        except urllib.error.HTTPError as e:
            err = e.read().decode("utf-8", errors="replace")
            print(f"Gemini API HTTP {e.code}: {err}", file=sys.stderr)
            return 1
        except (urllib.error.URLError, TimeoutError, RuntimeError) as e:
            print(f"Gemini API error: {e}", file=sys.stderr)
            return 1
    else:
        total_chunks = len(chunks)
        for idx, (chunk_files, diff_text) in enumerate(chunks, 1):
            chunk_header = cpr.format_chunk_header(idx, total_chunks, chunk_files)
            prompt = (
                f"PR #{pr_number}: {pr_title}\n\n"
                f"Description:\n{pr_body}\n\n"
                f"Changed files:\n{changed_files}\n\n"
                f"{chunk_header}"
                f"Diff:\n--- BEGIN DIFF ---\n{diff_text}\n--- END DIFF ---"
            )
            try:
                chunk_reviews.append(
                    call_gemini(api_key, model, prompt, thinking_level=thinking_level)
                )
            except urllib.error.HTTPError as e:
                err = e.read().decode("utf-8", errors="replace")
                print(f"Gemini API HTTP {e.code}: {err}", file=sys.stderr)
                return 1
            except (urllib.error.URLError, TimeoutError, RuntimeError) as e:
                print(f"Gemini API error: {e}", file=sys.stderr)
                return 1

    review = cpr.merge_chunk_reviews(chunk_reviews)
    upsert_comment(repo, pr_number, gh_token, review, head_sha=head_sha, model_name=model)
    print(f"Posted/updated Gemini API PR review comment for commit {head_sha}.")

    if cpr.review_has_blockers(review):
        print(
            "Gemini API review requested changes or reported blockers; failing check.",
            file=sys.stderr,
        )
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
