"""Manifest validation, cast assignments and pricing for the Town recorder."""

from __future__ import annotations

from dataclasses import dataclass
from decimal import Decimal
import json
from pathlib import Path
import re
import stat

MODEL = "gemini-3.8-flash-tts"
WAVE1 = "wave1_a1"
CAP = Decimal("1.00")  # Salim's Dec 5, 2026 approval for all of Wave 1.
MAX_OUTPUT_TOKENS = 1024
AUDIO_TOKENS_PER_SECOND = 25
PACK_DIALECTS = {"es": "es-PR", "fr": "fr-FR", "ar": "ar-XA"}
STORED_VOICE = re.compile(r"voice_[a-z0-9]+")

# Match plan.dart and page 31 section 6.1, in USD per million tokens.
PRICES = {
    ("batch", 2026): (Decimal("0.25"), Decimal("4.50")),
    ("standard", 2026): (Decimal("0.50"), Decimal("9.00")),
    ("batch", 2027): (Decimal("0.50"), Decimal("9.00")),
    ("standard", 2027): (Decimal("1.00"), Decimal("18.00")),
}

# Page 31 cast personas paired with their original Gemini voices. Keep the
# original prebuilt names here for validation when a default is upgraded.
# https://ai.google.dev/gemini-api/docs/speech-generation#prebuilt-voices
VOICE_PROFILES = {
    "mama": ("voice_thlgpp3y3u7y", "Warm, patient motherly mezzo with steady encouragement."),
    "papa": ("Algieba", "Grounded baritone with calm, practical warmth."),
    "abuela": (
        "Gacrux",
        "Warm, doting 70-year-old elderly grandmother with a noticeably deeper, softly "
        "weathered raspy contralto, unhurried melodic phrasing, clearly older and lower-pitched "
        "than a 30s mother.",
    ),
    "abuelo": ("Algenib", "Slightly gravelly elder bass-baritone with warm storyteller cadence."),
    "hermana": ("Leda", "Bright youthful soprano, lively and clearly articulated."),
    "duena": ("Kore", "Brisk, practical neighborly alto with warmth beneath her directness."),
    "colmado_clerk": ("Achird", "Welcoming shopkeeper with friendly energy and natural pauses for counts."),
    "fonda_cook": ("Rasalgethi", "Resonant jovial baritone projecting clearly from the kitchen."),
    "fonda_mesera": ("Laomedeia", "Light upbeat mezzo with the poise of a server."),
    "vecino": ("Zubenelgenubi", "Casual, friendly young neighbor with relaxed conversational diction."),
    "vecina": ("Despina", "Smooth low mezzo with a calm, approachable delivery."),
    "tienda_clerk": ("Autonoe", "Bright, helpful retail voice with polished articulation."),
    "guagua_driver": ("Schedar", "Steady warm baritone with clear transit-announcer diction."),
    "mechanic": ("Iapetus", "Practical, slightly raspy voice with direct, clear diction."),
    "bank_clerk": ("Erinome", "Composed mezzo with clear numbers and respectful formality."),
    "doctor": ("Vindemiatrix", "Measured, reassuring alto-mezzo with clear care vocabulary."),
    "pharmacist": ("Charon", "Calm, precise light baritone with crisp dosage and timing."),
    "boss": ("Alnilam", "Authoritative, composed baritone with fair, measured workplace clarity."),
    "spouse_f": ("Achernar", "Gentle mezzo with thoughtful, emotionally grounded clarity."),
    "spouse_m": ("Umbriel", "Warm, steady light baritone with attentive listening cadence."),
    "police_civic": ("Orus", "Calm, firm civic baritone with steady, reassuring clarity."),
    "vendor_plaza": ("Sadachbia", "Seasoned, cheerful market vendor with a lively melodic cadence."),
    "coqui_mascota": ("Puck", "Light, playful character voice with clear, natural articulation."),
    "epicier": ("Sadaltager", "Welcoming French shopkeeper baritone with crisp articles and numbers."),
    "voisine": ("Callirrhoe", "Warm articulate French neighbor with clear syllable boundaries."),
    "baqqal": ("Enceladus", "Warm, patient Arabic merchant with distinct noun and number endings."),
    "jara": ("voice_8sux89qs7ga5", "Calm Arabic neighbor, with clear vowel lengths and unhurried diction."),
}
VOICES = {
    **VOICE_PROFILES,
    "abuela": ("voice_470806xpb2y3", VOICE_PROFILES["abuela"][1]),
}
PACK_SPEAKERS = {
    "fr": {"epicier", "voisine"},
    "ar": {"baqqal", "jara"},
}
SPANISH_ACCENTS = {
    "abuela": "Puerto Rican island-interior / southern Spanish (Caguas–Ponce)",
    "abuelo": "Puerto Rican island-interior / southern Spanish (Caguas–Ponce)",
    "vendor_plaza": "Puerto Rican island-interior / southern Spanish (Caguas–Ponce)",
    "hermana": "Contemporary metro Puerto Rican Spanish",
    "coqui_mascota": "Contemporary metro Puerto Rican Spanish",
    "duena": "Crisp, professional San Juan Puerto Rican Spanish",
    "doctor": "Crisp, professional San Juan Puerto Rican Spanish",
    "police_civic": "Crisp, professional San Juan Puerto Rican Spanish",
    "boss": "Crisp, professional San Juan Puerto Rican Spanish",
    "vecina": "Everyday Santo Domingo / Cibao Dominican Spanish",
    "tienda_clerk": "Polished Bogotá Colombian Spanish",
    "mechanic": "Everyday Central Mexican Spanish",
    "bank_clerk": "Formal Lima Peruvian Spanish",
    "pharmacist": "Clear educated Havana Cuban Spanish",
    "spouse_m": "Warm Medellín Paisa Colombian Spanish",
}
PROOF_ACCENTS = {
    "epicier": "Standard Metropolitan French with natural liaison and elision.",
    "voisine": "Everyday standard Metropolitan French, with clear vowel distinctions.",
    "baqqal": "Clear educated Arabic with distinct singular, dual and plural endings.",
    "jara": "Speak only in educated Arabic with Egyptian Arabic phonetics. Keep vowel lengths distinct.",
}


class RecorderError(Exception):
    """An actionable recording or manifest error."""


def is_stored_voice(voice):
    return isinstance(voice, str) and STORED_VOICE.fullmatch(voice) is not None


def cast_conflict(slot):
    return RecorderError(f"Cast assignment conflicts with the recorded voice for {slot}")


def json_bytes(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":")).encode()


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise RecorderError(f"Duplicate JSON key {key!r}")
        result[key] = value
    return result


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique_object)
    except (ValueError, UnicodeError) as exc:
        raise RecorderError(f"Invalid JSON in {path}") from exc


def checked_path(root, *parts, directory=False):
    """Check every component, including dangling links and special files."""
    full = root.joinpath(*parts)
    current = root
    for part in parts:
        if part in {"", ".", ".."} or "/" in part or "\\" in part:
            raise RecorderError(f"Unsafe path component {part!r}")
        current = current / part
        try:
            mode = current.lstat().st_mode
        except FileNotFoundError:
            continue
        want_dir = current != full or directory
        if not (stat.S_ISDIR(mode) if want_dir else stat.S_ISREG(mode)):
            raise RecorderError(f"Unsafe path {current}: expected a regular {'directory' if want_dir else 'file'}")
    return full


def number(value, label):
    if type(value) not in (float, int):
        raise RecorderError(f"{label} must be a nonnegative number")
    parsed = Decimal(str(value))
    if not parsed.is_finite() or parsed < 0:
        raise RecorderError(f"{label} must be a nonnegative number")
    return parsed


def require_object(value, label):
    if not isinstance(value, dict):
        raise RecorderError(f"{label} must be an object")
    return value


@dataclass(frozen=True)
class Clip:
    id: str
    path: Path
    speaker: str
    voice_id: str
    voice: str
    text: str
    style: str
    seconds: Decimal
    tokens: int
    wave1: bool


@dataclass
class Pack:
    name: str
    directory: Path
    manifest: Path
    data: dict
    clips: dict

    @property
    def wave1(self):
        return self.data["costEstimate"].get("waves", {}).get(WAVE1)

    def matching_clips(self, wave, speakers):
        return [
            clip for clip in self.clips.values()
            if (wave == "all" or clip.wave1) and (not speakers or clip.speaker in speakers)
        ]

    def selection(self, wave, speakers, limit, resume, recovered=()):
        eligible = self.matching_clips(wave, speakers)
        pending = [
            clip for clip in eligible
            if clip.id not in recovered and (not resume or not recorded(clip.path))
        ]
        return pending[:limit], len(eligible) - len(pending)

    def counters(self):
        estimate = self.data["costEstimate"]
        return {
            "calls": self.data["ttsCallsExecuted"],
            "usd": estimate["amountSpentUsd"],
            "wave1Usd": self.wave1["amountSpentUsd"] if self.wave1 is not None else None,
        }


def recorded(path):
    try:
        info = path.lstat()
    except FileNotFoundError:
        return False
    if not stat.S_ISREG(info.st_mode):
        raise RecorderError(f"Unsafe output {path}")
    return info.st_size > 0


def clip_path(directory, dialect, value):
    parts = value.split("/") if isinstance(value, str) else []
    if (len(parts) != 3 or parts[:2] != ["audio", dialect]
            or not re.fullmatch(r"[A-Za-z0-9_-]+\.mp3", parts[-1])):
        raise RecorderError(f"Invalid Town MP3 path {value!r}")
    return checked_path(directory, *parts)


def stored_assignments(
    directory, dialect, manifest_clips, voices_file, voice_overrides: dict[str, str] | None = None,
):
    """Resolve custom assignments ahead of individually validated legacy voices."""
    prebuilt = {}
    custom = {}
    aliases = {}

    def remember(slot, voice, *, recorded=True):
        if not isinstance(slot, str) or not isinstance(voice, str):
            raise RecorderError("Invalid recorded voice assignment")
        if is_stored_voice(voice):
            if custom.setdefault(slot, voice) != voice:
                raise cast_conflict(slot)
        elif not recorded:
            raise RecorderError(f"Invalid stored Gemini voice for {slot}")
        else:
            speaker = slot.split("__", 1)[0]
            named = {profiles[speaker][0] for profiles in (VOICES, VOICE_PROFILES) if speaker in profiles}
            if voice not in named:
                raise RecorderError(f"Invalid recorded Gemini voice for {slot}")
            prebuilt.setdefault(slot, set()).add(voice)

    for raw in manifest_clips.values():
        clip = require_object(raw, "manifest clip")
        if "recordedVoice" in clip:
            remember(clip["voiceId"], clip["recordedVoice"])
        speaker, slot = clip.get("speakerId"), clip.get("voiceId")
        if isinstance(speaker, str) and isinstance(slot, str):
            aliases[speaker] = aliases[slot] = slot

    ledger = checked_path(directory, "audio", dialect, "recordings.json")
    if ledger.exists():
        entries = require_object(read_json(ledger)["clips"], "Dart ledger clips")
        for entry in entries.values():
            entry = require_object(entry, "Dart ledger entry")
            if entry.get("finished") is True:
                remember(entry["voiceId"], entry["storedVoice"])
    if voices_file is not None:
        for slot, voice in require_object(read_json(voices_file), "voice map").items():
            remember(slot, voice, recorded=False)
    if voice_overrides is not None:
        for alias, voice in require_object(voice_overrides, "voice overrides").items():
            if alias not in aliases:
                raise RecorderError(f"Unknown speaker or voice slot override {alias!r} in {directory.name}")
            remember(aliases[alias], voice, recorded=False)

    # An explicit cast can fill an unrecorded slot ahead of its default. A slot
    # with recorded prebuilt audio also considers a newly stored default.
    for slot in prebuilt:
        default = VOICES[slot.split("__", 1)[0]][0]
        if is_stored_voice(default):
            remember(slot, default)
    assigned = dict(custom)
    for slot, voices in prebuilt.items():
        if slot not in assigned:
            if len(voices) != 1:
                raise cast_conflict(slot)
            assigned[slot] = next(iter(voices))
    return assigned


def load_pack(root, name, voices_file=None, voice_overrides: dict[str, str] | None = None):
    if name not in PACK_DIALECTS:
        raise RecorderError(f"Unknown Town pack {name!r}")
    directory = checked_path(root, "content", "town", name, directory=True)
    manifest = checked_path(directory, "audio_manifest.json")
    data = require_object(read_json(manifest), "manifest")
    dialect = PACK_DIALECTS[name]
    if data.get("model") != MODEL or data.get("dialect") != dialect:
        raise RecorderError(f"{name} must use model {MODEL} and dialect {dialect}")
    if type(data.get("ttsCallsExecuted")) is not int or data["ttsCallsExecuted"] < 0:
        raise RecorderError("Invalid ttsCallsExecuted")
    estimate = require_object(data.get("costEstimate"), "costEstimate")
    number(estimate.get("amountSpentUsd"), "amountSpentUsd")
    number(estimate.get("retakeBufferMultiplier"), "retakeBufferMultiplier")
    wave1 = require_object(estimate.get("waves", {}), "waves").get(WAVE1)
    if name == "es" or wave1 is not None:
        wave1 = require_object(wave1, WAVE1)
        number(wave1.get("amountSpentUsd"), "wave1 amountSpentUsd")
        for field in ("pacingStandard", "pacingBaselineStyle"):
            if not isinstance(wave1.get(field), str) or not wave1[field].strip():
                raise RecorderError(f"Missing {WAVE1}.{field}")

    manifest_clips = require_object(data.get("clips"), "clips")
    stored = stored_assignments(directory, dialect, manifest_clips, voices_file, voice_overrides)
    clips = {}
    paths = set()
    assigned = {}
    for clip_id, raw in manifest_clips.items():
        clip = parse_clip(clip_id, raw, directory, name, dialect, wave1, stored)
        path_key = str(clip.path).casefold()
        if path_key in paths:
            raise RecorderError(f"Duplicate output path {clip.path}")
        paths.add(path_key)
        previous = assigned.setdefault(clip.voice.casefold(), clip.speaker)
        if previous != clip.speaker:
            raise RecorderError(f"Duplicate Gemini voice for {previous} and {clip.speaker}")
        clips[clip_id] = clip
    return Pack(name, directory, manifest, data, clips)


def parse_clip(
    clip_id, raw, directory, name, dialect, wave1, stored, voice_overrides: dict[str, str] | None = None,
):
    raw = require_object(raw, f"clip {clip_id}")
    for field in ("speakerId", "voiceId", "text", "style"):
        if not isinstance(raw.get(field), str) or not raw[field].strip():
            raise RecorderError(f"Clip {clip_id} has no {field}")
    speaker = raw["speakerId"]
    allowed = PACK_SPEAKERS.get(name, VOICES.keys() - set(PROOF_ACCENTS))
    expected_dialect = "ar-EG" if speaker == "jara" else dialect
    if speaker not in allowed or raw["voiceId"] != f"{speaker}__{expected_dialect}":
        raise RecorderError(f"Unknown or aliased voice for {clip_id}: {raw['voiceId']}")
    voice, persona = VOICES[speaker]
    slot = raw["voiceId"]
    assigned = stored.get(slot)
    if voice_overrides is not None:
        for alias in (speaker, slot):
            if alias in voice_overrides:
                candidate = voice_overrides[alias]
                if not is_stored_voice(candidate):
                    raise RecorderError(f"Invalid stored Gemini voice for {slot}")
                if is_stored_voice(assigned) and assigned != candidate:
                    raise cast_conflict(slot)
                assigned = candidate
    voice = assigned or voice
    meta = require_object(raw.get("metadata"), f"metadata of {clip_id}")
    wave = meta.get("wave")
    if wave is not None and (type(wave) is not int or wave not in (1, 2)):
        raise RecorderError(f"Invalid wave for clip {clip_id}")
    is_wave1 = wave == 1 or (wave is None and name in PACK_SPEAKERS and wave1 is None)
    style = raw["style"]
    if is_wave1 and wave1:
        label, baseline = wave1["pacingStandard"], wave1["pacingBaselineStyle"]
        if style.rstrip(".") == label:
            style = baseline
        elif label in style:
            style = style.replace(label, baseline.rstrip("."))
        elif baseline not in style:
            style = f"{style} {baseline}"
    if name == "es":
        accent = SPANISH_ACCENTS.get(speaker, "Everyday San Juan / Bayamón Puerto Rican Spanish")
        accent = f"{accent}, with natural rhythm and clear word boundaries for learners."
    else:
        accent = PROOF_ACCENTS[speaker]
    if type(meta.get("tok")) is not int or meta["tok"] < 0:
        raise RecorderError(f"Invalid token estimate for {clip_id}")
    # Retakes use the same budget estimate even after dur becomes playback time.
    duration = number(meta.get("dur"), f"duration of {clip_id}")
    estimate = number(meta.get("estimatedDur", meta["dur"]), f"estimatedDur of {clip_id}")
    if not duration or not estimate:
        raise RecorderError(f"Durations must be positive for {clip_id}")
    return Clip(
        clip_id, clip_path(directory, dialect, raw.get("path")),
        speaker, raw["voiceId"], voice, raw["text"], f"{style} {persona} {accent}",
        estimate, meta["tok"], is_wave1,
    )


def cost(route, year, input_tokens, output_tokens):
    input_price, output_price = PRICES[route, year]
    return (input_price * input_tokens + output_price * output_tokens) / 1_000_000


def estimate(route, year, clips):
    return cost(
        route, year, sum(clip.tokens for clip in clips),
        sum((clip.seconds for clip in clips), Decimal(0)) * AUDIO_TOKENS_PER_SECOND,
    )
