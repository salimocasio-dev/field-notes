#!/usr/bin/env python3
"""Design stored Gemini voices and record Spanish Town auditions."""

import argparse
import base64
import binascii
from datetime import timedelta
from decimal import Decimal, InvalidOperation
import json
import os
from pathlib import Path
import re
import sys
from types import SimpleNamespace

# Keep the executable dry run read-only, even on its first invocation.
sys.dont_write_bytecode = True

from record_town_audio import utc_now, year_at
from town_audio_gemini import (
    GOOGLE_HOST, Gemini, HttpFailure, decode_audio, decode_audio_chunks, encode_mp3,
    find_ffmpeg, request_body, usage_cost,
)
from town_audio_journal import atomic_json
from town_audio_plan import (
    AUDIO_TOKENS_PER_SECOND, MAX_OUTPUT_TOKENS, MODEL, PROOF_ACCENTS, SPANISH_ACCENTS, VOICES, RecorderError,
    cost, is_stored_voice, json_bytes,
)

DEFAULT_TEXT = "¡Hola, papá! Soy Abuela. Tengo sed, quiero un vaso de agua."
ABUELA_PROMPT = (
    "Elderly Puerto Rican grandmother in her early 70s, unmistakably older woman's voice with a "
    "noticeably deeper, warmer, softly weathered and gently raspy contralto timbre, loving "
    "unhurried island-interior (Caguas-Ponce) Puerto Rican melodic cadence, affectionate doting "
    "warmth speaking gently to a young grandchild, clearly older and lower-pitched than a 30s "
    "mother, clear learner-friendly articulation."
)
FEMALE_SPEAKERS = {
    "mama", "abuela", "hermana", "duena", "fonda_mesera", "vecina", "tienda_clerk",
    "bank_clerk", "friend_f", "doctor", "coworker", "spouse_f",
}
# Page 31, section 1: Spanish Wave 1 A1 cast.
WAVE1_SPEAKERS = {
    "mama", "papa", "abuela", "abuelo", "hermana", "coqui_mascota", "colmado_clerk",
    "fonda_cook", "fonda_mesera", "guagua_driver", "doctor", "police_civic", "vendor_plaza",
}
# Page 31 also lists these cast members, which do not yet have recorder slots.
DESIGN_ONLY_PROFILES = {
    "friend_m": ("Energetic youthful high tenor with bright warmth.", "Contemporary Caracas Venezuelan Spanish"),
    "friend_f": ("Lively, witty mezzo with bright playful cadence.", "Buenos Aires Rioplatense Spanish"),
    "coworker": ("Friendly mezzo with brisk, collegial warmth.", "Everyday Mexican Spanish"),
}
PRIMARY_LANGUAGE = "es-PR"
FALLBACK_LANGUAGE = "es-US"
DESIGN_INPUT_TOKENS = 80
PREVIEW_SECONDS = 8
# Published Gemini 3.8 Flash TTS serving limits. CreateVoice has no request
# field for limiting the preview. The Spanish request caps its output separately.
# https://ai.google.dev/gemini-api/docs/models/gemini-3.8-flash-tts
MODEL_INPUT_LIMIT = 8192
DESIGN_OUTPUT_LIMIT = 16384


def approved_amount(value):
    try:
        amount = Decimal(value)
    except InvalidOperation:
        amount = None
    if amount is None or not amount.is_finite() or amount <= 0:
        raise argparse.ArgumentTypeError("expected a positive, finite USD amount")
    return amount


def parse_args(argv):
    speakers = (VOICES.keys() - PROOF_ACCENTS.keys()) | DESIGN_ONLY_PROFILES.keys()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--speaker", required=True, choices=sorted(speakers))
    parser.add_argument("--takes", type=int, choices=range(1, 6), default=3)
    parser.add_argument("--out-dir", type=Path, help="directory for the MP3s and auditions.json")
    parser.add_argument("--sample-text", default=DEFAULT_TEXT, help="Spanish dialogue to synthesize verbatim")
    parser.add_argument("--dry-run", action="store_true", help="show requests and estimated cost offline")
    parser.add_argument("--approved-usd", type=approved_amount,
                        help="maximum total USD explicitly approved for this audition run")
    parser.add_argument("--allow-wave2", action="store_true",
                        help="confirm explicit approval to audition a Wave 2 speaker")
    args = parser.parse_args(argv)
    if not args.dry_run and args.out_dir is None:
        parser.error("--out-dir is required for a real audition")
    if not args.sample_text.strip():
        parser.error("--sample-text must contain dialogue")
    return args


def direction(speaker):
    if speaker in DESIGN_ONLY_PROFILES:
        persona, accent = DESIGN_ONLY_PROFILES[speaker]
    else:
        persona = VOICES[speaker][1]
        accent = SPANISH_ACCENTS.get(speaker, "Everyday San Juan / Bayamón Puerto Rican Spanish")
    design = ABUELA_PROMPT if speaker == "abuela" else f"{persona} Speak with a natural {accent} accent."
    audience = "a young grandchild" if speaker == "abuela" else "a young child"
    style = (
        f"{persona} Speak directly to {audience} with gentle, affectionate warmth and natural, "
        f"unhurried A1 pacing. Use {accent} with clear learner-friendly articulation. "
        "Speak only the supplied Spanish dialogue."
    )
    return design, style


def design_body(speaker, prompt, language):
    return {
        "store": True,
        "voice": {
            "model": MODEL,
            "type": "prompted",
            "display_name": f"{speaker}__{PRIMARY_LANGUAGE}",
            "gender": "female" if speaker in FEMALE_SPEAKERS else "male",
            "language_code": language,
            "prompted": {"input": prompt},
        },
    }


def create_voice(gemini, speaker, prompt, language):
    try:
        response = gemini.with_retries("POST", "voices", design_body(speaker, prompt, language))
    except HttpFailure as exc:
        locale_rejected = not exc.detail or re.search(r"es[-_]pr|language[_ ]?code|\blocale\b", exc.detail, re.I)
        if language != PRIMARY_LANGUAGE or exc.status != 400 or not locale_rejected:
            raise
        language = FALLBACK_LANGUAGE
        response = gemini.with_retries("POST", "voices", design_body(speaker, prompt, language))
    voice_id = response.get("id") or response.get("voice_id") or response.get("voiceId")
    if not is_stored_voice(voice_id):
        raise RecorderError("Voice Design returned a missing or invalid voice_id")
    return voice_id, response, language


def preview_audio(response):
    sample = response.get("sample_audio") or response.get("sampleAudio")
    mime = None
    if isinstance(sample, dict):
        mime = sample.get("mime_type") or sample.get("mimeType")
        sample = sample.get("data")
    if not isinstance(sample, str) or (mime is not None and not isinstance(mime, str)):
        raise RecorderError("Voice Design returned missing or malformed sample audio")
    try:
        audio = base64.b64decode(sample, validate=True)
    except (ValueError, binascii.Error) as exc:
        raise RecorderError("Voice Design returned invalid base64 sample audio") from exc
    if not mime or mime.lower().strip() == "application/octet-stream":
        wav = audio.startswith(b"RIFF") and audio[8:12] == b"WAVE"
        mime = "audio/wav" if wav else "audio/pcm;rate=24000;channels=1"
    return decode_audio_chunks([audio], mime)


def quote(args, prompt, style, year, reserve_year, out):
    payload = design_body(args.speaker, prompt, PRIMARY_LANGUAGE)
    print(f"Speaker prompt: {prompt}", file=out)
    print(f"POST https://{GOOGLE_HOST}/v1beta/voices", file=out)
    print(json.dumps(payload, ensure_ascii=False, indent=2), file=out)
    print(f"If {PRIMARY_LANGUAGE} is rejected, language_code becomes {FALLBACK_LANGUAGE}.", file=out)
    sample = SimpleNamespace(voice="voice_newid", text=args.sample_text, style=style)
    print(f"POST https://{GOOGLE_HOST}/v1beta/models/{MODEL}:generateContent", file=out)
    print("The sample request uses the newly returned voice ID in place of voice_newid.", file=out)
    print(json.dumps(request_body(sample), ensure_ascii=False, indent=2), file=out)
    design = cost("standard", year, DESIGN_INPUT_TOKENS, PREVIEW_SECONDS * AUDIO_TOKENS_PER_SECOND)
    # Estimate one text token per four UTF-8 bytes and two spoken words per second.
    input_tokens = (len(args.sample_text.encode()) + len(style.encode()) + 3) // 4
    seconds = max(Decimal("1"), Decimal(len(args.sample_text.split())) / 2)
    sample_cost = cost("standard", year, input_tokens, seconds * AUDIO_TOKENS_PER_SECOND)
    print(f"Estimated design cost per take: ${design:.6f} USD (80 input tokens, 8 s preview)", file=out)
    print(f"Estimated Spanish sample cost per take: ${sample_cost:.6f} USD "
          f"({input_tokens} input tokens, {seconds:.1f} s audio)", file=out)
    print(f"Estimated total for {args.takes} takes: ${args.takes * (design + sample_cost):.6f} USD "
          f"({year} standard pricing)", file=out)
    # Reserve the worst case for both accepted POSTs in every take up front.
    # An estimate based on average preview or dialogue length cannot cap a bill.
    ceiling = args.takes * cost("standard", reserve_year, 2 * MODEL_INPUT_LIMIT,
                                DESIGN_OUTPUT_LIMIT + MAX_OUTPUT_TOKENS)
    print(f"Maximum for this run: ${ceiling:.6f} USD "
          f"({reserve_year} standard pricing, model and request token limits).", file=out)
    return ceiling


def open_auditions(directory, speaker):
    directory.mkdir(parents=True, exist_ok=True)
    index = directory / "auditions.json"
    existing = next(directory.glob("take_*.mp3"), None)
    if existing is not None:
        raise RecorderError(f"Audition output already exists: {existing}")
    auditions = {"speaker": speaker, "takes": []}
    # Reserve the output directory before the first paid request.
    with index.open("xb") as file:
        file.write(json_bytes(auditions) + b"\n")
    return index, auditions


def save_mp3(path, ffmpeg, audio):
    mp3 = encode_mp3(ffmpeg, *audio)
    with path.open("xb") as file:
        file.write(mp3)
    return path.name


def run(argv=None, *, out=None, err=None, now=utc_now):
    args = parse_args(argv)
    out = sys.stdout if out is None else out
    err = sys.stderr if err is None else err
    prompt, style = direction(args.speaker)
    start = now()
    year = year_at(start)
    # Use next year's higher price when running close to the tariff change.
    reserve_year = year_at(start + timedelta(days=1))
    ceiling = quote(args, prompt, style, year, reserve_year, out)
    if args.dry_run:
        return 0

    key = os.environ.get("GEMINI_API_KEY", "").strip()
    try:
        if not key:
            raise RecorderError("GEMINI_API_KEY is required for Voice Design")
        if args.speaker not in WAVE1_SPEAKERS and not args.allow_wave2:
            raise RecorderError(f"{args.speaker} is outside Wave 1. Pass --allow-wave2 only "
                                "with explicit approval for this speaker.")
        if args.approved_usd is None or args.approved_usd < ceiling:
            raise RecorderError(f"This run requires explicit approval of ${ceiling:.6f} USD. "
                                "Pass the approved limit with --approved-usd.")
        ffmpeg = find_ffmpeg()
        index, auditions = open_auditions(args.out_dir, args.speaker)
        gemini = Gemini(key)
        language = PRIMARY_LANGUAGE
        for take in range(1, args.takes + 1):
            voice_id, response, language = create_voice(gemini, args.speaker, prompt, language)
            entry = {"take": take, "voiceId": voice_id}
            auditions["takes"].append(entry)
            print(f"Take {take}: {voice_id}", file=out, flush=True)
            atomic_json(index, auditions)
            entry["previewMp3"] = save_mp3(
                args.out_dir / f"take_{take}_preview.mp3", ffmpeg, preview_audio(response),
            )
            atomic_json(index, auditions)
            sample = SimpleNamespace(voice=voice_id, text=args.sample_text, style=style)
            response = gemini.generate(sample)
            entry["spanishMp3"] = save_mp3(
                args.out_dir / f"take_{take}_es.mp3", ffmpeg, decode_audio(response),
            )
            atomic_json(index, auditions)
            paid, _ = usage_cost(response, "standard", year_at(now()))
            entry["sampleCostUsd"] = float(paid)
            atomic_json(index, auditions)
        print(f"Auditions saved to {index}", file=out)
        return 0
    except (RecorderError, OSError) as exc:
        message = str(exc)
        if key:
            message = message.replace(key, "***")
        print(f"Town voice design: {message}", file=err)
        return 1


if __name__ == "__main__":
    sys.exit(run())
