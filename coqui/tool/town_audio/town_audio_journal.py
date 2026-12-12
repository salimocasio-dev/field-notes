"""Shared budget, crash recovery and atomic publication for paid Town runs."""

from contextlib import contextmanager
from decimal import Decimal
import fcntl
from hashlib import sha256
import json
import math
import os
import re
import subprocess
import tempfile
from uuid import uuid4

from town_audio_gemini import request_body
from town_audio_plan import (
    PACK_DIALECTS, RecorderError, checked_path, json_bytes, number, read_json, require_object,
)


def fsync_directory(path):
    fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def atomic_bytes(path, data, mode=0o600):
    with tempfile.NamedTemporaryFile(dir=path.parent, prefix=".town-audio-", delete=False) as tmp:
        try:
            os.fchmod(tmp.fileno(), mode)
            tmp.write(data)
            tmp.flush()
            os.fsync(tmp.fileno())
            tmp.close()
            os.replace(tmp.name, path)
            fsync_directory(path.parent)
        finally:
            if os.path.exists(tmp.name):
                os.unlink(tmp.name)


def atomic_json(path, value):
    atomic_bytes(path, json_bytes(value) + b"\n")


def probe_mp3_duration(path):
    try:
        result = subprocess.run([
            "ffprobe", "-v", "error", "-show_entries", "format=duration",
            "-of", "default=noprint_wrappers=1:nokey=1", path,
        ], capture_output=True, check=True, timeout=10)
        return float(result.stdout)
    except (OSError, subprocess.SubprocessError, ValueError) as exc:
        raise RecorderError(f"ffprobe could not measure MP3 duration for {path.name}") from exc


def checked_duration(seconds):
    duration = round(float(number(seconds, "MP3 duration")), 3)
    if not math.isfinite(duration) or duration <= 0:
        raise RecorderError("MP3 duration must be finite and positive after rounding")
    return duration


def manifest_bytes(pack):
    # The Spanish manifest uses a compact header and one line per clip.
    with pack.manifest.open("rb") as source:
        first_line = source.readline()
    if first_line.rstrip().endswith(b',"clips":{') and list(pack.data)[-1] == "clips":
        header = {key: value for key, value in pack.data.items() if key != "clips"}
        clip_lines = [
            json_bytes(clip_id) + b":" + json_bytes(clip)
            for clip_id, clip in pack.data["clips"].items()
        ]
        return json_bytes(header)[:-1] + b',"clips":{\n' + b",\n".join(clip_lines) + b"\n}}\n"
    return json.dumps(pack.data, ensure_ascii=False, indent=2).encode() + b"\n"


@contextmanager
def recording_lock(town):
    path = checked_path(town, ".town-audio.lock")
    fd = os.open(path, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600)
    try:
        # POSIX record lock, also used by the Dart Day-1 recorder.
        try:
            fcntl.lockf(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as exc:
            raise RecorderError("Another Town audio recorder holds the checkout lock") from exc
        yield
    finally:
        os.close(fd)


def fingerprint(clip):
    return sha256(json_bytes([clip.path.name, clip.wave1, request_body(clip)])).hexdigest()


def dart_spend(town, name, dialect):
    directory = checked_path(town, name, "audio", dialect, directory=True)
    ledger = checked_path(directory, "recordings.json")
    if any(checked_path(directory, ledger.name + suffix).exists() for suffix in (".tmp", ".pending")):
        raise RecorderError(f"Unsettled Dart Day-1 ledger at {ledger}")
    if not ledger.exists():
        return Decimal(0)
    data = require_object(read_json(ledger), "Dart ledger")
    total = number(data.get("totalUsd"), "Dart totalUsd")
    entries = require_object(data.get("clips"), "Dart ledger clips").values()
    # Old ledgers can contain unfinished takes. All their spend counts.
    entries_total = sum(
        (number(require_object(entry, "Dart ledger entry").get("usd"), "Dart clip usd")
         for entry in entries),
        Decimal(0),
    )
    return max(total, entries_total)


def other_spend(town, pack, journal):
    """Manifest spend and unresolved charges from all packs, plus the Dart ledger."""
    total = Decimal(0)
    for name, dialect in PACK_DIALECTS.items():
        total += dart_spend(town, name, dialect)
        manifest = checked_path(town, name, "audio_manifest.json")
        if manifest.exists():
            estimate = require_object(
                require_object(read_json(manifest), "manifest").get("costEstimate"), "costEstimate"
            )
            total += number(estimate.get("amountSpentUsd"), f"{name} amountSpentUsd")
        if name != pack.name:
            state_path = checked_path(journal.directory, f"{name}.json")
            if state_path.exists():
                state = require_object(read_json(state_path), f"{name} journal")
                total += number(state.get("heldUsd"), f"{name} heldUsd")
    return total


class Journal:
    def __init__(self, town, pack, *, duration_probe=probe_mp3_duration):
        self.pack = pack
        self.duration_probe = duration_probe
        self.directory = checked_path(town, ".town-audio", directory=True)
        self.path = checked_path(self.directory, f"{pack.name}.json")
        if self.path.exists():
            self.state = require_object(read_json(self.path), "Town audio journal")
            if self.state.get("version") != 1:
                raise RecorderError("Unsupported Town audio journal version")
        else:
            self.state = {
                "version": 1, "failedUsd": 0, "heldUsd": 0,
                "reservations": {}, "batch": None, "commit": None,
            }
        self.reservations = require_object(self.state.get("reservations"), "journal reservations")
        if self.held() != number(self.state.get("heldUsd"), "journal heldUsd"):
            raise RecorderError("Town audio journal has inconsistent budget holds")
        for clip_id, entry in self.reservations.items():
            clip = pack.clips.get(clip_id)
            if clip is None or entry.get("fingerprint") != fingerprint(clip):
                raise RecorderError(f"Pending request no longer matches clip {clip_id}")
            if (entry.get("route") not in {"standard", "batch"} or entry.get("year") not in (2026, 2027)
                    or not isinstance(entry.get("token"), str)
                    or not re.fullmatch(r"[0-9a-f]{32}", entry["token"])):
                raise RecorderError(f"Invalid journal reservation for {clip_id}")

    def held(self):
        return number(self.state.get("failedUsd"), "journal failedUsd") + sum(
            (number(require_object(entry, "reservation").get("maxUsd"), "reservation maxUsd")
             for entry in self.reservations.values()), Decimal(0),
        )

    def save(self):
        self.state["heldUsd"] = float(self.held())
        self.directory.mkdir(exist_ok=True)
        atomic_json(self.path, self.state)

    def reserve(self, group, route, year, batch=None):
        for clip, maximum in group:
            if clip.id in self.reservations:
                raise RecorderError(f"Already reserved {clip.id}")
            self.reservations[clip.id] = {
                "fingerprint": fingerprint(clip), "token": uuid4().hex,
                "route": route, "year": year, "maxUsd": float(maximum),
            }
        if batch is not None:
            self.state["batch"] = batch
        self.save()

    def artifact(self, clip_id, suffix):
        token = self.reservations[clip_id]["token"]
        return checked_path(self.directory, token + suffix)

    def cache_response(self, clip_id, response):
        atomic_json(self.artifact(clip_id, ".response"), response)

    def finish(self, clip_id, unpublished=Decimal(0)):
        response = self.artifact(clip_id, ".response")
        self.state["failedUsd"] = float(number(self.state["failedUsd"], "journal failedUsd") + unpublished)
        del self.reservations[clip_id]
        self.state["commit"] = None
        self.save()
        response.unlink(missing_ok=True)

    def publish(self, clip, mp3, paid):
        stage = self.artifact(clip.id, ".mp3")
        atomic_bytes(stage, mp3, mode=0o644)
        before = self.pack.counters()
        after = {
            "calls": before["calls"] + 1,
            "usd": float(number(before["usd"], "amountSpentUsd") + paid),
            "wave1Usd": before["wave1Usd"],
        }
        if clip.wave1 and after["wave1Usd"] is not None:
            after["wave1Usd"] = float(number(after["wave1Usd"], "wave1 amountSpentUsd") + paid)
        self.state["commit"] = {
            "id": clip.id, "before": before, "after": after, "sha256": sha256(mp3).hexdigest(),
            "dur": checked_duration(self.duration_probe(stage)),
        }
        self.save()
        self.recover_commit()

    def recover_commit(self):
        """Replay an interrupted audio/manifest publication exactly once."""
        commit = self.state["commit"]
        if commit is None:
            return None
        clip_id = commit["id"]
        clip = self.pack.clips[clip_id]
        stage = self.artifact(clip_id, ".mp3")
        target = checked_path(self.pack.directory, *clip.path.relative_to(self.pack.directory).parts)
        counters = self.pack.counters()
        if counters not in (commit["before"], commit["after"]):
            raise RecorderError(f"Manifest counters changed while publishing {clip_id}")
        candidate = stage if stage.exists() else target
        if not candidate.exists() or sha256(candidate.read_bytes()).hexdigest() != commit["sha256"]:
            raise RecorderError(f"Cannot recover MP3 publication for {clip_id}")
        # Older journals may have been interrupted on either side of the rename.
        if "dur" not in commit:
            commit["dur"] = checked_duration(self.duration_probe(candidate))
            self.save()
        duration = checked_duration(commit["dur"])
        if stage.exists():
            target.parent.mkdir(parents=True, exist_ok=True)
            os.replace(stage, target)
            fsync_directory(target.parent)
            fsync_directory(stage.parent)
        raw = self.pack.data["clips"][clip_id]
        meta = raw["metadata"]
        if counters == commit["before"] or "estimatedDur" not in meta or meta["dur"] != duration:
            after = commit["after"]
            meta.setdefault("estimatedDur", meta["dur"])
            meta["dur"] = duration
            raw["recordedVoice"] = clip.voice
            self.pack.data["ttsCallsExecuted"] = after["calls"]
            self.pack.data["costEstimate"]["amountSpentUsd"] = after["usd"]
            if self.pack.wave1 is not None:
                self.pack.wave1["amountSpentUsd"] = after["wave1Usd"]
            mode = self.pack.manifest.stat().st_mode & 0o777
            atomic_bytes(self.pack.manifest, manifest_bytes(self.pack), mode)
        self.finish(clip_id)
        return clip_id
