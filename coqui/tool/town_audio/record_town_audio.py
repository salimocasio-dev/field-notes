#!/usr/bin/env python3
"""Record approved Town audio with Gemini 3.8 Flash TTS."""

import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from decimal import Decimal
import os
from pathlib import Path
import shutil
import sys
from uuid import uuid4

# Keep the executable dry run read-only, even on its first invocation.
sys.dont_write_bytecode = True

from town_audio_gemini import (
    AmbiguousRequest, Gemini, HttpFailure, TRANSIENT, decode_audio, encode_mp3,
    find_ffmpeg, inline_results, reservation_cost, usage_cost,
)
from town_audio_journal import Journal, other_spend, recording_lock
from town_audio_plan import (
    CAP, MAX_OUTPUT_TOKENS, PACK_DIALECTS, RecorderError, WAVE1, checked_path, estimate,
    is_stored_voice, load_pack, number, read_json, recorded,
)

REPO = Path(__file__).resolve().parents[3]
WORKERS = 3
BATCH_SIZE = 24


def parse_args(argv):
    def positive(value):
        try:
            count = int(value)
        except ValueError as exc:
            raise argparse.ArgumentTypeError("--limit requires a positive integer") from exc
        if count < 1:
            raise argparse.ArgumentTypeError("--limit requires a positive integer")
        return count

    parser = argparse.ArgumentParser(
        description=f"{__doc__} Reads the pack's cast_voices.json when present.",
    )
    parser.add_argument("--pack", choices=PACK_DIALECTS, default="es")
    parser.add_argument("--wave", choices=(WAVE1, "all"), default=WAVE1)
    parser.add_argument("--speakers", help="comma-separated manifest speaker IDs")
    parser.add_argument(
        "--voices", type=Path,
        help="flat JSON map of slot IDs to Gemini voices, overriding the pack cast per slot",
    )
    parser.add_argument(
        "--voice-override", action="append", default=[], metavar="SPEAKER=VOICE_ID",
        help="override one or more cast slots with stored Gemini voices (comma-separated or repeated)",
    )
    parser.add_argument("--limit", type=positive, help="maximum newly requested clips")
    parser.add_argument("--dry-run", action="store_true", help="show the plan without recording")
    parser.add_argument("--batch", action="store_true", help="use the Gemini Batch API")
    parser.add_argument("--resume", action="store_true", default=True, help="skip nonempty MP3s (default)")
    parser.add_argument("--no-resume", dest="resume", action="store_false", help="allow retakes")
    args = parser.parse_args(argv)
    args.speakers = set() if args.speakers is None else set(args.speakers.split(","))
    if "" in args.speakers:
        parser.error("--speakers needs comma-separated nonempty speaker IDs")
    overrides = {}
    for group in args.voice_override:
        for assignment in group.split(","):
            speaker, _, voice = assignment.partition("=")
            if not speaker or not is_stored_voice(voice):
                parser.error("--voice-override needs speaker=voice_... or voiceSlot=voice_...")
            if overrides.setdefault(speaker, voice) != voice:
                parser.error(f"Conflicting --voice-override for {speaker}")
    args.voice_override = overrides
    return args


def select(pack, args, recovered=()):
    unknown = args.speakers - {clip.speaker for clip in pack.clips.values()}
    if unknown:
        raise RecorderError(f"Unknown speakers in {pack.name}: {', '.join(sorted(unknown))}")
    clips, skipped = pack.selection(args.wave, args.speakers, args.limit, args.resume, recovered)
    if args.voices is not None and not pack.has_cast:
        missing = sorted({c.voice_id for c in clips if not c.voice.startswith("voice_")})
        if missing:
            raise RecorderError(f"Missing stored voices for {', '.join(missing)}")
    return clips, skipped


def report_voice_changes(pack, args, clips, out):
    """Compare the planned cast with the recorded voice on existing MP3s."""
    scheduled = {clip.id for clip in clips}
    existing = Counter()
    retakes = Counter()
    for clip in pack.matching_clips(args.wave, args.speakers):
        previous = pack.data["clips"][clip.id].get("recordedVoice")
        if clip.voice is not None and previous and previous != clip.voice and recorded(clip.path):
            change = (clip.speaker, previous, clip.voice)
            existing[change] += 1
            if clip.id in scheduled:
                retakes[change] += 1
    for change, count in sorted(existing.items()):
        speaker, previous, assigned = change
        scheduled_count = retakes[change]
        print(f"  {speaker} recordings with {previous}: {count} existing, "
              f"{scheduled_count} scheduled for retake with {assigned}, "
              f"{count - scheduled_count} kept with {previous}.", file=out)


def report_unassigned(pack, args, out):
    slots = sorted({
        clip.voice_id for clip in pack.matching_clips(args.wave, args.speakers) if clip.voice is None
    })
    if slots:
        print(f"  Skipping unassigned cast slots: {', '.join(slots)}. Assign a voice with --voices.", file=out)


def report(root, pack, args, clips, skipped, out):
    route = "batch" if args.batch else "standard"
    seconds = sum((clip.seconds for clip in clips), Decimal(0))
    pending_voices = {clip.voice_id: clip for clip in clips}
    print(f"{pack.name} {args.wave} ({route}): {len(clips)} pending clips, {skipped} skipped", file=out)
    print(f"Duration: {seconds:.2f} seconds. Distinct voices: {len(pending_voices)} (pending clips only)", file=out)
    voices = pending_voices
    if pack.has_cast:
        print("Cast for matching clips:", file=out)
        voices = {clip.voice_id: clip for clip in pack.matching_clips(args.wave, args.speakers)}
    for clip in voices.values():
        pace = f" | {clip.cast.speed} ({clip.cast.speed_multiplier}x)" if clip.cast else ""
        print(f"  {clip.speaker} ({clip.voice_id}): {clip.voice or 'unassigned'}{pace}", file=out)
    report_unassigned(pack, args, out)
    report_voice_changes(pack, args, clips, out)
    buffer = number(pack.data["costEstimate"]["retakeBufferMultiplier"], "retake buffer")
    for year in (2026, 2027):
        usd = estimate(route, year, clips)
        print(f"{year} {route}: ${usd:.6f} estimated, ${usd * buffer:.6f} with retake buffer", file=out)
    for clip in clips:
        print(clip.path.relative_to(root).as_posix(), file=out)


def year_at(when):
    return 2026 if when.year <= 2026 else 2027


def affordable_group(clips, count, remaining, route, year):
    group = []
    for clip in clips[:count]:
        maximum = reservation_cost(clip, route, year)
        if maximum > remaining:
            break
        group.append((clip, maximum))
        remaining -= maximum
    if not group:
        raise RecorderError(f"Wave 1 ${CAP} cap: insufficient unreserved budget for {clips[0].id}")
    return group


def definitely_rejected(error):
    return 400 <= error.status < 500 and error.status != 408


def standard_response(gemini, journal, clip, now):
    year = year_at(now())
    try:
        response = gemini.generate(clip)
    except HttpFailure as exc:
        if not (definitely_rejected(exc) or exc.status in TRANSIENT):
            raise
        journal.cache_response(clip.id, {"rejected": exc.status})
    else:
        journal.cache_response(clip.id, {"response": response, "year": year})


def apply_response(journal, clip, ffmpeg, out):
    entry = journal.reservations[clip.id]
    path = journal.artifact(clip.id, ".response")
    if not path.exists():
        raise RecorderError(f"Unknown result for {clip.id}; its budget remains held")
    result = read_json(path)
    if "rejected" in result:
        journal.finish(clip.id)
        raise RecorderError(f"Gemini rejected {clip.id} (status {result['rejected']})")

    maximum = number(entry["maxUsd"], "maximum call cost")
    response = result["response"]
    try:
        paid, output_tokens = usage_cost(response, entry["route"], result.get("year", entry["year"]))
    except RecorderError:
        journal.finish(clip.id, maximum)
        raise
    if paid > maximum or output_tokens > MAX_OUTPUT_TOKENS:
        journal.finish(clip.id, paid)
        raise RecorderError(f"Gemini billed above its reserved cost for {clip.id}")
    try:
        audio, input_options = decode_audio(response)
    except RecorderError:
        journal.finish(clip.id, paid)
        raise
    # A local encode failure leaves the paid response available on the next run.
    journal.publish(clip, encode_mp3(ffmpeg, audio, input_options), paid)
    print(f"Recorded {clip.id} (${paid:.8f})", file=out)


def recover_standard(journal, ffmpeg, out):
    done = set()
    errors = []
    for clip_id, entry in list(journal.reservations.items()):
        if entry["route"] != "standard":
            continue
        try:
            apply_response(journal, journal.pack.clips[clip_id], ffmpeg, out)
            done.add(clip_id)
        except RecorderError as exc:
            errors.append(f"{clip_id}: {exc}")
    if errors:
        raise RecorderError("\n".join(errors))
    return done


def run_standard(gemini, journal, ffmpeg, clips, remaining, now, out):
    with ThreadPoolExecutor(max_workers=WORKERS) as executor:
        index = 0
        while index < len(clips):
            year = year_at(now() + timedelta(minutes=2))
            group = affordable_group(clips[index:], WORKERS, remaining(), "standard", year)
            journal.reserve(group, "standard", year)
            jobs = [
                (clip, executor.submit(standard_response, gemini, journal, clip, now))
                for clip, _ in group
            ]
            errors = []
            for clip, future in jobs:
                try:
                    future.result()
                    apply_response(journal, clip, ffmpeg, out)
                except RecorderError as exc:
                    errors.append(f"{clip.id}: {exc}")
            if errors:
                raise RecorderError("\n".join(errors))
            index += len(group)


def batch_usage_year(operation, fallback):
    end = operation.get("metadata", {}).get("endTime")
    if isinstance(end, str):
        try:
            return year_at(datetime.fromisoformat(end.replace("Z", "+00:00")).astimezone(timezone.utc))
        except ValueError:
            pass
    return fallback


def recover_batch(gemini, journal, ffmpeg, out):
    batch = journal.state["batch"]
    if batch is None:
        return set()
    ids = batch["ids"]
    pending = [clip_id for clip_id in ids if clip_id in journal.reservations]
    if pending:
        if not batch["name"]:
            raise RecorderError(
                f"Batch submission {batch['displayName']} has an unknown outcome. "
                "Find its job in Gemini before reconciling the journal. Its budget remains held."
            )
        uncached = [clip_id for clip_id in pending if not journal.artifact(clip_id, ".response").exists()]
        if uncached:
            operation = gemini.poll_batch(batch["name"])
            if "error" in operation:
                raise RecorderError(f"{batch['name']} failed. Its budget remains held for reconciliation.")
            replies = inline_results(operation, ids)
            year = batch_usage_year(operation, batch["year"])
            for clip_id in uncached:
                entry = replies.get(clip_id)
                if entry is None:
                    continue
                if isinstance(entry.get("response"), dict):
                    journal.cache_response(clip_id, {"response": entry["response"], "year": year})
                elif isinstance(entry.get("error"), dict):
                    journal.cache_response(clip_id, {"rejected": entry["error"].get("code", "unknown")})
    errors = []
    for clip_id in pending:
        try:
            apply_response(journal, journal.pack.clips[clip_id], ffmpeg, out)
        except RecorderError as exc:
            errors.append(f"{clip_id}: {exc}")
    if all(clip_id not in journal.reservations for clip_id in ids):
        journal.state["batch"] = None
        journal.save()
    if errors:
        raise RecorderError("\n".join(errors))
    return set(ids)


def run_batch(gemini, journal, ffmpeg, clips, remaining, now, out):
    index = 0
    while index < len(clips):
        started = now()
        # Batch may take up to 24 hours. Hold the higher price near New Year.
        reserve_year = year_at(started + timedelta(days=1))
        group = affordable_group(clips[index:], BATCH_SIZE, remaining(), "batch", reserve_year)
        selected = [clip for clip, _ in group]
        batch = {
            "ids": [clip.id for clip in selected],
            "displayName": f"coqui-{journal.pack.name}-{uuid4().hex}",
            "year": year_at(started), "name": None,
        }
        journal.reserve(group, "batch", reserve_year, batch=batch)
        try:
            batch["name"] = gemini.start_batch(batch["displayName"], selected)
        except HttpFailure as exc:
            if definitely_rejected(exc):
                for clip in selected:
                    journal.finish(clip.id)
                journal.state["batch"] = None
                journal.save()
            raise
        except AmbiguousRequest as exc:
            raise RecorderError(f"Batch submission {batch['displayName']}: {exc}. Budget remains held.") from exc
        journal.save()
        print(f"Submitted {batch['name']} ({len(selected)} clips)", file=out)
        recover_batch(gemini, journal, ffmpeg, out)
        index += len(selected)


def utc_now():
    return datetime.now(timezone.utc)


def run(argv=None, *, root=REPO, out=None, err=None, now=utc_now):
    args = parse_args(argv)
    out = sys.stdout if out is None else out
    err = sys.stderr if err is None else err
    root = root.resolve()
    key = ""
    try:
        pack = load_pack(root, args.pack, args.voices, args.voice_override)
        clips, skipped = select(pack, args)
        if args.dry_run:
            report(root, pack, args, clips, skipped, out)
            return 0
        if any(not clip.wave1 for clip in clips):
            raise RecorderError("Recording is approved for Wave 1 A1 clips only")
        key = os.environ.get("GEMINI_API_KEY", "").strip()
        if not key:
            raise RecorderError("GEMINI_API_KEY is required for recording")
        ffmpeg = find_ffmpeg()
        gemini = Gemini(key)
        town = checked_path(root, "content", "town", directory=True)
        with recording_lock(town):
            # Recheck manifest and outputs after acquiring the shared lock.
            pack = load_pack(root, args.pack, args.voices, args.voice_override)
            clips, _ = select(pack, args)
            if any(not clip.wave1 for clip in clips):
                raise RecorderError("Recording is approved for Wave 1 A1 clips only")
            journal = Journal(town, pack)
            budget = other_spend(town, pack, journal) - number(pack.counters()["usd"], "amountSpentUsd")

            def remaining():
                return CAP - budget - number(pack.counters()["usd"], "amountSpentUsd") - journal.held()

            recovered = {journal.recover_commit()}
            recovered.update(recover_batch(gemini, journal, ffmpeg, out))
            recovered.update(recover_standard(journal, ffmpeg, out))
            clips, skipped = select(pack, args, recovered)
            if clips and not shutil.which("ffprobe"):
                raise RecorderError("ffprobe is required on PATH")
            print(f"{len(clips)} pending clips, {skipped} skipped", file=out)
            report_unassigned(pack, args, out)
            report_voice_changes(pack, args, clips, out)
            route = "batch" if args.batch else "standard"
            retakes = number(pack.data["costEstimate"]["retakeBufferMultiplier"], "retake buffer")
            projected = estimate(route, year_at(now()), clips) * retakes
            if projected > remaining():
                raise RecorderError(
                    f"Wave 1 ${CAP} cap: estimated {route} cost with retakes is ${projected:.6f}, "
                    f"with ${remaining():.6f} available. Choose a smaller selection or batch pricing."
                )
            if args.batch:
                run_batch(gemini, journal, ffmpeg, clips, remaining, now, out)
            else:
                run_standard(gemini, journal, ffmpeg, clips, remaining, now, out)
        return 0
    except (RecorderError, OSError, KeyError, ValueError, TypeError) as exc:
        message = str(exc)
        if key:
            message = message.replace(key, "***")
        print(f"Town audio: {message}", file=err)
        return 1


if __name__ == "__main__":
    sys.exit(run())
