#!/usr/bin/env python3
"""Offline end-to-end and recovery checks for the Town audio recorder."""

import base64
from collections import deque
from contextlib import contextmanager, redirect_stderr
from datetime import datetime, timezone
from decimal import Decimal
import io
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch
import wave

sys.path.insert(0, str(Path(__file__).resolve().parent))

import design_town_voice as design
import record_town_audio as cli
import town_audio_gemini as rest
from town_audio_journal import Journal, manifest_bytes, recording_lock
from town_audio_plan import (
    CAP, MAX_OUTPUT_TOKENS, PACK_DIALECTS, PRICES, VOICE_PROFILES, VOICES, RecorderError, load_pack,
    stored_assignments,
)


NOW = datetime(2026, 12, 4, tzinfo=timezone.utc)
PCM = bytes(range(8))
MP3 = b"mock encoded audio"
API_KEY = "test-key-never-sent"
MODEL_PATH = "/v1beta/models/gemini-3.8-flash-tts"
SLOW_GUIDANCE = "Speak slowly with natural pauses."
FAST_GUIDANCE = "Use a clear, conversational tempo."


def wav_bytes():
    stream = io.BytesIO()
    with wave.open(stream, "wb") as audio:
        audio.setparams((1, 2, 24000, 0, "NONE", "not compressed"))
        audio.writeframes(PCM)
    return stream.getvalue()


def reply(data=PCM, mime="audio/L16;codec=pcm;rate=24000", finish="STOP"):
    return {
        "candidates": [{
            "finishReason": finish,
            "content": {"parts": [{"inlineData": {
                "mimeType": mime, "data": base64.b64encode(data).decode(),
            }}]},
        }],
        "usageMetadata": {
            "promptTokenCount": 25, "candidatesTokenCount": 50, "thoughtsTokenCount": 5,
        },
    }


def batch_result(*pairs, name="batches/alpha"):
    return {
        "name": name, "done": True,
        "metadata": {
            "state": "BATCH_STATE_SUCCEEDED", "endTime": "2026-12-04T18:00:00Z",
            "output": {"inlinedResponses": {"inlinedResponses": [
                {"metadata": {"key": clip_id}, **value} for clip_id, value in pairs
            ]}},
        },
    }


def fixture_clip(clip_id, speaker, dialect, wave_no):
    metadata = {"dur": 2, "tok": 10}
    if wave_no is not None:
        metadata["wave"] = wave_no
    return {
        "path": f"audio/{dialect}/{clip_id}.mp3",
        "speakerId": speaker,
        "voiceId": f"{speaker}__{'ar-EG' if speaker == 'jara' else dialect}",
        "text": "¿Perdón? <short pause> ¡Sí!",
        "style": "A1 Gentle Slow." if dialect == "es-PR" else "Warm proof-pack delivery.",
        "metadata": metadata,
    }


class FakeHttp:
    def __init__(self, responses):
        self.responses = deque(responses)
        self.requests = []

    def connection(self, host, timeout):
        tester = self

        class Connection:
            def request(self, method, path, body, headers):
                tester.requests.append((host, method, path, body, headers, timeout))

            def getresponse(self):
                next_response = tester.responses.popleft()
                if isinstance(next_response, Exception):
                    raise next_response
                status, value, *headers = next_response
                response = Mock(status=status, length=0)
                response.getheader.side_effect = (headers[0] if headers else {}).get
                response.read.return_value = (
                    value if isinstance(value, bytes) else json.dumps(value).encode()
                )
                return response

            def close(self):
                pass

        return Connection()


class TownAudioTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name).resolve()
        self.town = self.root / "content" / "town"
        self.manifest = self.make_pack("es")
        self.pack_dir = self.manifest.parent
        self.state = self.town / ".town-audio" / "es.json"
        # Every test fails if a paid request or real encode escapes mocks.
        for module, name in ((rest.http.client, "HTTPSConnection"), (rest.subprocess, "run")):
            stub = patch.object(module, name, side_effect=AssertionError(f"Unexpected {name}"))
            stub.start()
            self.addCleanup(stub.stop)

    def make_pack(self, pack, *, amount=0, count=0, clips=None):
        dialect = PACK_DIALECTS[pack]
        estimate = {"amountSpentUsd": amount, "retakeBufferMultiplier": 1.25}
        if pack == "es":
            estimate["waves"] = {
                "wave1_a1": {
                    "amountSpentUsd": amount,
                    "pacingStandard": "A1 Gentle Slow",
                    "pacingBaselineStyle": "Patient and slow with clear consonants.",
                },
                "wave2_a2": {"amountSpentUsd": 0},
            }
            if clips is None:
                clips = {
                    "third": fixture_clip("third", "mama", dialect, 1),
                    "first": fixture_clip("first", "papa", dialect, 1),
                    "second": fixture_clip("second", "mama", dialect, 1),
                    "later": fixture_clip("later", "mama", dialect, None),
                }
        if clips is None:
            speaker = "jara" if pack == "ar" else "epicier"
            clips = {"proof": fixture_clip("proof", speaker, dialect, None)}
        path = self.town / pack / "audio_manifest.json"
        manifest = {
            "model": "gemini-3.8-flash-tts", "dialect": dialect, "ttsCallsExecuted": count,
            "costEstimate": estimate, "clips": clips,
        }
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(manifest), encoding="utf-8")
        return path

    def edit_manifest(self, edit):
        data = self.data()
        edit(data)
        self.manifest.write_text(json.dumps(data), encoding="utf-8")

    def write_cast(self, edit=lambda data: None):
        config = {
            "schemaVersion": 1, "packCode": "es", "provider": "google_gemini_tts",
            "model": "gemini-3.8-flash-tts",
            "speedPresets": {
                "slow": {"multiplier": 1.0, "styleGuidance": SLOW_GUIDANCE},
                "faster": {"multiplier": 1.15, "styleGuidance": FAST_GUIDANCE},
            },
            "voices": [
                {"slotId": "mama__es-PR", "characterId": "mama", "dialect": "es-PR",
                 "voiceId": "voice_registry", "voiceKind": "stored_custom", "status": "active",
                 "speed": "slow", "speedMultiplier": 1.0},
                {"slotId": "papa__es-PR", "characterId": "papa", "dialect": "es-PR",
                 "voiceId": "Puck", "voiceKind": "prebuilt", "status": "active",
                 "speed": "faster", "speedMultiplier": 1.15},
            ],
        }
        edit(config)
        path = self.pack_dir / "cast_voices.json"
        path.write_text(json.dumps(config), encoding="utf-8")
        return path

    def data(self):
        return json.loads(self.manifest.read_text(encoding="utf-8"))

    def output(self, name):
        return self.pack_dir / "audio" / "es-PR" / f"{name}.mp3"

    def run_cli(self, *args, root=None):
        out, err = io.StringIO(), io.StringIO()
        exit_code = cli.run(list(args), root=root or self.root, out=out, err=err, now=lambda: NOW)
        return exit_code, out.getvalue(), err.getvalue()

    def run_design(self, *args, speaker="abuela", approved_usd="0.50"):
        out, err = io.StringIO(), io.StringIO()
        budget = ["--approved-usd", approved_usd] if approved_usd is not None else []
        status = design.run(["--speaker", speaker, *budget, *args], out=out, err=err, now=lambda: NOW)
        return status, out.getvalue(), err.getvalue()

    @contextmanager
    def offline(self, *responses, ffmpeg_error=False, probe_output=b"3.456789\n", gemini_sleep=lambda _: None):
        http = FakeHttp(responses)

        def ffmpeg(command, **kwargs):
            if command[0] == "ffprobe":
                self.assertEqual(Path(command[-1]).read_bytes(), MP3)
                return subprocess.CompletedProcess(command, 0, probe_output, b"")
            if "-version" in command:
                return subprocess.CompletedProcess(command, 0, b"ffmpeg", b"")
            if ffmpeg_error:
                raise subprocess.CalledProcessError(1, command)
            return subprocess.CompletedProcess(command, 0, MP3, b"")

        def gemini(key):
            return rest.Gemini(key, throttle=rest.Throttle(interval=0), sleep=gemini_sleep)

        with (
            patch.dict("os.environ", {"GEMINI_API_KEY": API_KEY}),
            patch.object(rest.http.client, "HTTPSConnection", side_effect=http.connection),
            patch.object(rest.shutil, "which", return_value="/mock/ffmpeg"),
            patch.object(rest.subprocess, "run", side_effect=ffmpeg) as encode,
            patch.object(cli, "Gemini", side_effect=gemini),
            patch.object(design, "Gemini", side_effect=gemini),
        ):
            yield http, encode
            self.assertFalse(http.responses, f"Responses left unused: {len(http.responses)}")

    def test_voice_design_dry_run_quotes_exact_payload_without_key_or_side_effects(self):
        directory = self.root / "uncreated" / "auditions"
        with patch.object(design, "os") as os_access, patch.object(design, "find_ffmpeg") as ffmpeg:
            os_access.environ.get.side_effect = AssertionError("Dry run read the key")
            status, out, err = self.run_design("--out-dir", str(directory), "--dry-run", approved_usd=None)
        self.assertEqual((status, err), (0, ""))
        ffmpeg.assert_not_called()
        self.assertFalse(directory.parent.exists())
        payload = json.JSONDecoder().raw_decode(out[out.index("{"):])[0]
        self.assertEqual(payload, {"store": True, "voice": {
            "model": "gemini-3.8-flash-tts", "type": "prompted", "display_name": "abuela__es-PR",
            "gender": "female", "language_code": "es-PR", "prompted": {"input": design.ABUELA_PROMPT},
        }})
        self.assertIn(design.DEFAULT_TEXT, out)
        self.assertIn("$0.001840 USD (80 input tokens, 8 s preview)", out)
        self.assertIn("Estimated total for 3 takes", out)
        self.assertIn("Maximum for this run: $0.494592 USD", out)

    def test_design_requires_approved_ceiling_before_either_paid_request(self):
        directory = self.root / "unapproved"
        for approval in (None, "0.494591"):
            with self.subTest(approval=approval), self.offline() as (http, ffmpeg):
                status, out, err = self.run_design("--out-dir", str(directory), approved_usd=approval)
                self.assertEqual(status, 1)
                self.assertIn("Maximum for this run: $0.494592 USD", out)
                self.assertIn("--approved-usd", err)
                self.assertFalse(http.requests)
                ffmpeg.assert_not_called()
                self.assertFalse(directory.exists())

    def test_wave2_design_requires_explicit_opt_in_in_addition_to_budget(self):
        directory = self.root / "wave2"
        with self.offline() as (http, _):
            status, _, err = self.run_design("--takes", "1", "--out-dir", str(directory), speaker="mechanic")
            self.assertEqual(status, 1)
            self.assertIn("--allow-wave2", err)
            self.assertFalse(http.requests)
            self.assertFalse(directory.exists())
        with self.offline((400, {"error": {"message": "Invalid gender"}})) as (http, _):
            status, _, err = self.run_design("--takes", "1", "--out-dir", str(directory),
                                             "--allow-wave2", speaker="mechanic")
            self.assertEqual(status, 1)
            self.assertIn("HTTP 400", err)
            self.assertEqual(len(http.requests), 1)

    def test_voice_design_validates_spanish_cast_and_cli_options(self):
        status, out, err = self.run_design("--dry-run", speaker="mechanic")
        self.assertEqual((status, err), (0, ""))
        self.assertIn('"gender": "male"', out)
        self.assertIn("Central Mexican Spanish", out)
        for args in (
            ["--speaker", "jara", "--dry-run"],
            ["--speaker", "abuela", "--takes", "0", "--dry-run"],
            ["--speaker", "abuela", "--takes", "6", "--dry-run"],
            ["--speaker", "abuela", "--sample-text", " ", "--dry-run"],
            ["--speaker", "abuela", "--approved-usd", "NaN", "--dry-run"],
            ["--speaker", "abuela", "--approved-usd", "Infinity", "--dry-run"],
            ["--speaker", "abuela"],
        ):
            with self.subTest(args=args), redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                design.run(args)

    def test_voice_design_three_takes_synthesize_and_encode_both_samples(self):
        directory = self.root / "auditions"
        wav = wav_bytes()
        pcm64 = base64.b64encode(PCM).decode()
        wav64 = base64.b64encode(wav).decode()
        voices = [
            (201, {"id": "voice_one", "sample_audio": {"mime_type": "audio/wav", "data": wav64}}),
            (200, {"voice_id": "voice_two", "sampleAudio": {"mimeType": "audio/pcm", "data": pcm64}}),
            (200, {"voiceId": "voice_three", "sample_audio": wav64}),
        ]
        spanish = " ¡Ven acá! <short pause> Te guardé un vaso de agua.  "
        responses = [step for voice in voices for step in (voice, (200, reply()))]
        with self.offline(*responses) as (http, ffmpeg):
            status, out, err = self.run_design("--out-dir", str(directory), "--sample-text", spanish,
                                               approved_usd="0.494592")
        self.assertEqual((status, err), (0, ""))
        self.assertEqual(len(http.requests), 6)
        expected = {"speaker": "abuela", "takes": []}
        for take, voice_id in enumerate(("voice_one", "voice_two", "voice_three"), 1):
            create, sample = http.requests[(take - 1) * 2:take * 2]
            self.assertEqual(create[:3], (rest.GOOGLE_HOST, "POST", "/v1beta/voices"))
            self.assertEqual(create[4]["x-goog-api-key"], API_KEY)
            self.assertEqual(json.loads(create[3]), design.design_body("abuela", design.ABUELA_PROMPT, "es-PR"))
            self.assertEqual(sample[:3], (rest.GOOGLE_HOST, "POST", f"{MODEL_PATH}:generateContent"))
            synthesis = json.loads(sample[3])
            self.assertEqual(synthesis["generationConfig"]["speechConfig"]["voiceConfig"], {"voice": voice_id})
            part = synthesis["contents"][0]["parts"][0]
            self.assertEqual(part["text"], spanish)
            self.assertIn("young grandchild", part["speechMetadata"]["style"])
            self.assertIn("weathered raspy contralto", part["speechMetadata"]["style"])
            self.assertIn("Caguas–Ponce", part["speechMetadata"]["style"])
            self.assertIn(f"Take {take}: {voice_id}", out)
            preview, speech = f"take_{take}_preview.mp3", f"take_{take}_es.mp3"
            for filename in (preview, speech):
                self.assertEqual((directory / filename).read_bytes(), MP3)
            expected["takes"].append({
                "take": take, "voiceId": voice_id, "previewMp3": preview, "spanishMp3": speech,
                "sampleCostUsd": 0.0005075,
            })
        self.assertEqual(json.loads((directory / "auditions.json").read_text()), expected)
        self.assertEqual(ffmpeg.call_count, 7)  # preflight and six encodes
        inputs = [call.kwargs["input"] for call in ffmpeg.call_args_list[1:]]
        self.assertEqual(inputs, [wav, PCM, PCM, PCM, wav, PCM])
        for call, audio in zip(ffmpeg.call_args_list[1:], inputs):
            self.assertIn("wav" if audio == wav else "s16le", call.args[0])

    def test_voice_design_falls_back_only_on_locale_400_and_preserves_prompt(self):
        saved = {"voiceId": "voice_valid", "sampleAudio": base64.b64encode(PCM).decode()}
        for label, detail in (
            ("locale", {"error": {"message": "Unsupported language_code es-PR"}}),
            ("empty", b""),
        ):
            with self.subTest(label=label), self.offline(
                (400, detail), (201, saved), (200, reply()),
            ) as (http, _):
                directory = self.root / label
                self.assertEqual(self.run_design("--takes", "1", "--out-dir", str(directory))[0], 0)
                first, second = [json.loads(request[3]) for request in http.requests[:2]]
                self.assertEqual(first["voice"]["language_code"], "es-PR")
                self.assertEqual(second["voice"].pop("language_code"), "es-US")
                first["voice"].pop("language_code")
                self.assertEqual(first, second)
                self.assertEqual(second["voice"]["display_name"], "abuela__es-PR")

    def test_voice_design_never_replays_unrelated_or_ambiguous_creation_failures(self):
        failures = (
            (400, {"error": {"message": "Invalid gender"}}),
            (500, {"error": {"message": "Internal error"}}),
            (201, b"{"), TimeoutError("post outcome unknown"),
        )
        for position, failure in enumerate(failures):
            with self.subTest(failure=failure), self.offline(failure) as (http, ffmpeg):
                directory = self.root / str(position)
                status, _, err = self.run_design("--out-dir", str(directory))
                self.assertEqual(status, 1, err)
                self.assertEqual(len(http.requests), 1)
                self.assertEqual(ffmpeg.call_count, 1)

    def test_voice_design_rejects_invalid_id_before_encoding_or_synthesis(self):
        directory = self.root / "invalid"
        with self.offline((201, {"voiceId": "voice_INVALID"})) as (http, ffmpeg):
            status, _, err = self.run_design("--out-dir", str(directory))
        self.assertEqual(status, 1)
        self.assertIn("invalid voice_id", err)
        self.assertEqual(len(http.requests), 1)
        self.assertEqual(ffmpeg.call_count, 1)

    def test_voice_design_rejects_malformed_preview_audio(self):
        for sample in ("bad!", "AA==", base64.b64encode(wav_bytes()[:-4]).decode()):
            with self.subTest(sample=sample), self.assertRaises(RecorderError):
                design.preview_audio({"sample_audio": sample})

    def test_voice_design_retains_paid_ids_and_completed_audio_on_sample_failure(self):
        directory = self.root / "partial"
        preview = base64.b64encode(PCM).decode()
        with self.offline(
            (200, {"id": "voice_first", "sample_audio": preview}), (200, reply()),
            (201, {"id": "voice_second", "sample_audio": preview}), (500, {}),
        ) as (http, ffmpeg):
            status, out, err = self.run_design("--out-dir", str(directory))
        self.assertEqual(status, 1)
        self.assertIn("HTTP 500", err)
        self.assertIn("Take 2: voice_second", out)
        self.assertEqual(len(http.requests), 4)
        self.assertEqual(ffmpeg.call_count, 4)
        first, second = json.loads((directory / "auditions.json").read_text())["takes"]
        self.assertEqual(first["spanishMp3"], "take_1_es.mp3")
        self.assertEqual(second, {"take": 2, "voiceId": "voice_second", "previewMp3": "take_2_preview.mp3"})
        self.assertFalse((directory / "take_2_es.mp3").exists())

    def test_voice_design_and_synthesis_share_retry_policy(self):
        directory = self.root / "rate-limited"
        preview = base64.b64encode(PCM).decode()
        pauses = []
        with self.offline(
            (429, {}, {"Retry-After": "105"}), (201, {"id": "voice_valid", "sample_audio": preview}),
            (429, {}, {"Retry-After": "9" * 5000}), (503, {}), (503, {}), (200, reply()),
            gemini_sleep=pauses.append,
        ) as (http, _):
            status, _, err = self.run_design("--takes", "1", "--out-dir", str(directory))
        self.assertEqual((status, err), (0, ""))
        self.assertEqual(pauses, [105, 120, 2, 5])
        paths = [request[2] for request in http.requests]
        self.assertEqual(paths, ["/v1beta/voices"] * 2 + [f"{MODEL_PATH}:generateContent"] * 4)

    def test_rate_limit_retry_budget_is_bounded(self):
        pauses = []
        with self.offline(*([(429, {})] * 5), gemini_sleep=pauses.append) as (http, ffmpeg):
            status, _, err = self.run_cli("--limit", "1")
        self.assertEqual(status, 1)
        self.assertIn("429", err)
        self.assertEqual(pauses, [5, 15, 30, 60])
        self.assertEqual(len(http.requests), 5)
        self.assertEqual(ffmpeg.call_count, 1)

    def test_default_throttle_spaces_all_request_starts_four_seconds_apart(self):
        elapsed = 0
        pauses = []

        def sleep(seconds):
            nonlocal elapsed
            elapsed += seconds
            pauses.append(seconds)

        throttle = rest.Throttle(clock=lambda: elapsed, sleep=sleep)
        client = rest.Gemini(API_KEY, throttle=throttle, sleep=sleep)
        http = FakeHttp([(201, {}), (200, reply()), (200, reply())])
        clip = load_pack(self.root, "es").clips["third"]
        with patch.object(rest.http.client, "HTTPSConnection", side_effect=http.connection):
            client.with_retries("POST", "voices", {})
            client.generate(clip)
            client.generate(clip)
        self.assertEqual(pauses, [4.0, 4.0])
        self.assertEqual(elapsed, 8.0)
        self.assertEqual(len(http.requests), 3)

    def test_voice_design_preflight_refuses_missing_dependencies_and_existing_outputs(self):
        directory = self.root / "auditions"
        with patch.dict("os.environ", {}, clear=True):
            self.assertIn("GEMINI_API_KEY", self.run_design("--out-dir", str(directory))[2])
        with patch.dict("os.environ", {"GEMINI_API_KEY": API_KEY}), patch.object(
            rest.shutil, "which", return_value=None,
        ):
            self.assertIn("ffmpeg", self.run_design("--out-dir", str(directory))[2])
        self.assertFalse(directory.exists())
        directory.mkdir()
        for name in ("take_5_es.mp3", "auditions.json"):
            existing = directory / name
            existing.write_bytes(b"previous audition")
            with self.offline() as (http, _):
                self.assertEqual(self.run_design("--out-dir", str(directory), "--takes", "1")[0], 1)
            self.assertFalse(http.requests)
            self.assertEqual(existing.read_bytes(), b"previous audition")
            existing.unlink()

    def test_real_manifests_wave_filter_order_and_voice_uniqueness(self):
        pack = load_pack(cli.REPO, "es")
        wave1, skipped = pack.selection("wave1_a1", set(), None, False)
        all_clips = pack.matching_clips("all", set())
        self.assertGreaterEqual(len(wave1), 860)
        self.assertLessEqual(len(wave1), 3200)
        self.assertEqual(len(all_clips) - len(wave1), 370)
        self.assertEqual(skipped, 0)
        self.assertEqual([c.id for c in all_clips], list(pack.data["clips"]))
        self.assertEqual([c.id for c in wave1], [
            k for k, c in pack.data["clips"].items() if c["metadata"].get("wave") == 1
        ])
        self.assertEqual(len({c.voice for c in wave1}), 13)
        recordable, _ = pack.selection("all", set(), None, False)
        self.assertEqual(recordable, [c for c in all_clips if c.cast.voice is not None])
        self.assertEqual(len({c.voice for c in recordable}), len({c.speaker for c in recordable}))
        grandma = next(clip for clip in wave1 if clip.speaker == "abuela")
        self.assertEqual(grandma.cast.speed, "a1_gentle_slow_faster")
        self.assertEqual(grandma.cast.speed_multiplier, Decimal("1.15"))
        self.assertIn(grandma.cast.style_guidance, grandma.style)
        for code in ("fr", "ar"):
            with self.subTest(pack=code):
                proof = load_pack(cli.REPO, code)
                matches = proof.matching_clips("wave1_a1", set())
                self.assertEqual(len(matches), 56)
                self.assertTrue(all(c.cast.speed == "a1_gentle_slow" for c in matches))
                self.assertEqual(proof.selection("wave1_a1", set(), None, False)[0],
                                 [c for c in matches if c.cast.voice is not None])

    def test_cast_defaults_and_pacing_reach_the_offline_request(self):
        self.write_cast()
        cue = "Say the count distinctly."
        self.edit_manifest(lambda data: data["clips"]["first"].update(
            style=f"A1 Gentle Slow. Patient and slow with clear consonants. {cue} {FAST_GUIDANCE}",
        ))
        pack = load_pack(self.root, "es")
        mama, papa = (pack.clips[id] for id in ("third", "first"))
        self.assertEqual((mama.voice, mama.cast.speed, mama.cast.speed_multiplier),
                         ("voice_registry", "slow", Decimal(1)))
        self.assertEqual((papa.voice, papa.cast.speed, papa.cast.speed_multiplier),
                         ("Puck", "faster", Decimal("1.15")))
        self.assertEqual((papa.seconds, papa.tokens), (Decimal(2), 10))
        status, out, err = self.run_cli("--dry-run", "--speakers", "papa")
        self.assertEqual((status, err), (0, ""))
        self.assertIn("papa (papa__es-PR): Puck | faster (1.15x)", out)
        with self.offline((200, reply())) as (http, _):
            self.assertEqual(self.run_cli("--speakers", "papa")[0], 0)
        payload = json.loads(http.requests[0][3])
        part = payload["contents"][0]["parts"][0]
        self.assertEqual(part["text"], self.data()["clips"]["first"]["text"])
        self.assertEqual(part["speechMetadata"]["style"], papa.style)
        self.assertEqual(papa.style.count(FAST_GUIDANCE), 1)
        self.assertIn(cue, papa.style)
        self.assertIn(VOICES["papa"][1], papa.style)
        self.assertIn("Puerto Rican Spanish", papa.style)
        self.assertNotIn("A1 Gentle Slow", papa.style)
        self.assertNotIn("Patient and slow", papa.style)
        self.assertEqual(payload["generationConfig"]["speechConfig"],
                         {"voiceConfig": {"prebuiltVoiceConfig": {"voiceName": "Puck"}}})

    def test_cast_swaps_preserve_mixed_history_and_python_resume(self):
        def add_history(data):
            data["clips"]["third"]["recordedVoice"] = "voice_before"
            data["clips"]["second"]["recordedVoice"] = "Puck"

        self.edit_manifest(add_history)
        ledger = self.output("third").with_name("recordings.json")
        ledger.parent.mkdir(parents=True)
        ledger.write_text(json.dumps({"totalUsd": 0, "clips": {"old": {
            "finished": True, "voiceId": "mama__es-PR", "storedVoice": "voice_ledger", "usd": 0,
        }}}))
        for id in ("third", "second"):
            self.output(id).write_bytes(b"previous recording")
        cast = self.write_cast()
        args = ("--speakers", "mama")
        self.assertEqual(load_pack(self.root, "es").clips["third"].voice, "voice_registry")
        self.write_cast(lambda data: data["voices"][0].update(voiceId="Kore", voiceKind="prebuilt"))
        with self.offline() as (http, _):
            code, out, err = self.run_cli(*args)
        self.assertEqual((code, err), (0, ""))
        self.assertIn("0 pending clips, 2 skipped", out)
        self.assertFalse(http.requests)
        with self.offline((200, reply())) as (http, _):
            self.assertEqual(self.run_cli(*args, "--no-resume", "--limit", "1")[0], 0)
        payload = json.loads(http.requests[0][3])
        self.assertEqual(payload["generationConfig"]["speechConfig"]["voiceConfig"],
                         {"prebuiltVoiceConfig": {"voiceName": "Kore"}})
        self.assertEqual(self.data()["clips"]["third"]["recordedVoice"], "Kore")
        self.assertEqual(self.data()["clips"]["second"]["recordedVoice"], "Puck")
        self.assertEqual(load_pack(self.root, "es").clips["second"].voice, "Kore")
        cast.unlink()
        with self.assertRaisesRegex(RecorderError, "Invalid recorded Gemini voice"):
            load_pack(self.root, "es")

    def test_cast_partial_override_precedence_and_explicit_conflicts(self):
        self.write_cast()
        voice_map = self.root / "voices.json"
        voice_map.write_text(json.dumps({"mama__es-PR": "Kore"}))
        args = ("--voices", str(voice_map), "--dry-run")
        code, out, err = self.run_cli(*args)
        self.assertEqual((code, err), (0, ""))
        self.assertIn("mama (mama__es-PR): Kore | slow (1.0x)", out)
        self.assertIn("papa (papa__es-PR): Puck | faster (1.15x)", out)
        pack = load_pack(self.root, "es", voice_map, {"papa": "voice_other"})
        self.assertEqual(pack.clips["first"].voice, "voice_other")
        self.assertIn(FAST_GUIDANCE, pack.clips["first"].style)
        self.assertIn("Conflicting explicit voices", self.run_cli(*args, "--voice-override", "mama=voice_new")[2])
        voice_map.write_text(json.dumps({"mama__es-PR": "puck"}))
        self.assertIn("Duplicate Gemini voice", self.run_cli(*args)[2])
        voice_map.write_text(json.dumps({"mama__es-PR": "voice_BAD"}))
        self.assertIn("Invalid Gemini voice", self.run_cli(*args)[2])

    def test_pending_cast_requires_explicit_override_even_after_a_recording(self):
        def set_pending(data):
            data["voices"][1].update(voiceId=None, voiceKind="unassigned", status="pending")

        self.write_cast(set_pending)
        pack = load_pack(self.root, "es")
        self.assertIsNone(pack.clips["first"].voice)
        self.assertIn(FAST_GUIDANCE, pack.clips["first"].style)
        code, out, err = self.run_cli("--dry-run")
        self.assertEqual((code, err), (0, ""))
        self.assertIn("papa (papa__es-PR): unassigned | faster (1.15x)", out)
        self.assertIn("Skipping unassigned cast slots: papa__es-PR", out)
        with self.offline((200, reply()), (200, reply())) as (http, _):
            self.assertEqual(self.run_cli()[0], 0)
        voices = [
            json.loads(req[3])["generationConfig"]["speechConfig"]["voiceConfig"]
            for req in http.requests
        ]
        self.assertEqual(voices, [{"voice": "voice_registry"}] * 2)

        voice_map = self.root / "voices.json"
        voice_map.write_text(json.dumps({"papa__es-PR": "voice_once"}))
        with self.offline((200, reply())) as (http, _):
            self.assertEqual(self.run_cli("--voices", str(voice_map))[0], 0)
        self.assertEqual(len(http.requests), 1)
        self.assertEqual(self.data()["clips"]["first"]["recordedVoice"], "voice_once")
        with self.offline() as (http, _):
            self.assertEqual(self.run_cli("--speakers", "papa", "--no-resume")[0], 0)
        self.assertFalse(http.requests)
        override = load_pack(self.root, "es", voice_overrides={"papa": "voice_next"})
        self.assertEqual(override.clips["first"].voice, "voice_next")

    def test_invalid_cast_is_refused_before_dependencies_or_calls(self):
        cases = (
            ("Duplicate cast slotId", lambda d: d["voices"].append(d["voices"][0])),
            ("Unknown cast speed preset", lambda d: d["voices"][1].update(speed="missing")),
            ("speedMultiplier", lambda d: d["voices"][1].update(speedMultiplier=1)),
            ("styleGuidance", lambda d: d["speedPresets"]["slow"].update(styleGuidance=" ")),
            ("multiplier", lambda d: d["speedPresets"]["slow"].update(multiplier=float("inf"))),
            ("multiplier", lambda d: d["speedPresets"]["slow"].update(multiplier=0)),
            ("Invalid active cast voice", lambda d: d["voices"][1].update(voiceId="voice_BAD")),
            ("Invalid active cast voice", lambda d: d["voices"][0].update(voiceId="Puck")),
            ("Invalid pending cast voice", lambda d: d["voices"][0].update(status="pending")),
            ("no matching cast slot", lambda d: d["voices"].pop(0)),
        )
        for message, edit in cases:
            with self.subTest(message=message), patch.object(cli, "find_ffmpeg") as ffmpeg:
                self.write_cast(edit)
                for args in ((), ("--dry-run",)):
                    code, _, err = self.run_cli(*args)
                    self.assertEqual(code, 1)
                    self.assertIn(message, err)
                ffmpeg.assert_not_called()

    def test_manifest_serialization_preserves_real_pack_layout(self):
        for code in PACK_DIALECTS:
            with self.subTest(pack=code):
                pack = load_pack(cli.REPO, code)
                self.assertEqual(manifest_bytes(pack), pack.manifest.read_bytes())

    def test_day1_ledger_and_explicit_map_keep_character_voices_across_modes(self):
        ledger = self.output("third").with_name("recordings.json")
        ledger.parent.mkdir(parents=True)
        ledger.write_text(json.dumps({"totalUsd": 0, "clips": {"earlier": {
            "finished": True, "voiceId": "papa__es-PR", "storedVoice": "voice_papa1", "usd": 0,
        }}}))
        _, out, _ = self.run_cli("--dry-run")
        self.assertIn("papa (papa__es-PR): voice_papa1", out)
        voices = self.root / "voices.json"
        voices.write_text(json.dumps({"mama__es-PR": "voice_mama2"}))
        result = batch_result(("third", {"response": reply()}))
        with self.offline((200, {"name": "batches/test"}), (200, result)) as (http, _):
            self.assertEqual(self.run_cli("--voices", str(voices), "--batch", "--limit", "1")[0], 0)
        requests = json.loads(http.requests[0][3])["batch"]["inputConfig"]["requests"]["requests"]
        self.assertEqual(requests[0]["request"]["generationConfig"]["speechConfig"]["voiceConfig"],
                         {"voice": "voice_mama2"})
        self.assertEqual(self.data()["clips"]["third"]["recordedVoice"], "voice_mama2")
        _, out, _ = self.run_cli("--dry-run")
        self.assertIn("mama (mama__es-PR): voice_mama2", out)
        voices.write_text(json.dumps({"papa__es-PR": "voice_different"}))
        with self.offline():
            self.assertIn("conflicts with the recorded voice", self.run_cli("--voices", str(voices))[2])

    def test_abuela_default_upgrades_legacy_recordings_to_approved_voice(self):
        slot = "abuela__es-PR"
        take_two = "voice_470806xpb2y3"
        self.assertEqual(VOICES["abuela"], (take_two, VOICE_PROFILES["abuela"][1]))
        legacy = {"voiceId": slot, "speakerId": "abuela", "recordedVoice": "Gacrux"}
        approved = {**legacy, "recordedVoice": take_two}
        for entries in ({"old": legacy}, {"old": legacy, "new": approved}, {"new": approved, "old": legacy}):
            with self.subTest(order=tuple(entries)):
                self.assertEqual(stored_assignments(self.pack_dir, "es-PR", entries, None), {slot: take_two})

    def test_legacy_prebuilt_upgrades_from_default_map_override_or_recording(self):
        slot = "papa__es-PR"
        legacy = {"voiceId": slot, "speakerId": "papa", "recordedVoice": "Algieba"}
        custom = {**legacy, "recordedVoice": "voice_papa"}
        self.assertEqual(stored_assignments(self.pack_dir, "es-PR", {"old": legacy}, None),
                         {slot: "Algieba"})
        for entries in ({"old": legacy, "new": custom}, {"new": custom, "old": legacy}):
            self.assertEqual(stored_assignments(self.pack_dir, "es-PR", entries, None),
                             {slot: "voice_papa"})
        self.assertEqual(stored_assignments(
            self.pack_dir, "es-PR", {"old": legacy}, None, {"papa": "voice_papa"},
        ), {slot: "voice_papa"})
        voices = self.root / "voices.json"
        voices.write_text(json.dumps({slot: "voice_papa"}))
        self.assertEqual(stored_assignments(self.pack_dir, "es-PR", {"old": legacy}, voices),
                         {slot: "voice_papa"})
        with patch.dict(VOICES, {"papa": ("voice_papa", VOICES["papa"][1])}):
            self.assertEqual(stored_assignments(self.pack_dir, "es-PR", {"old": legacy}, None),
                             {slot: "voice_papa"})
            with self.assertRaisesRegex(RecorderError, "conflicts with the recorded voice"):
                stored_assignments(self.pack_dir, "es-PR", {"old": legacy}, None,
                                   {slot: "voice_conflict"})
        for malformed in ("NotAValidPrebuilt", "voice_INVALID"):
            invalid = {**legacy, "recordedVoice": malformed}
            with self.subTest(malformed=malformed), self.assertRaisesRegex(
                RecorderError, "Invalid recorded Gemini voice",
            ):
                stored_assignments(self.pack_dir, "es-PR", {"old": invalid, "new": custom}, None)

    def test_cast_rejects_conflicting_custom_assignments_among_all_explicit_sources(self):
        slot = "abuela__es-PR"
        clip = {"voiceId": slot, "speakerId": "abuela", "recordedVoice": "voice_manifest"}
        ledger = self.output("first").with_name("recordings.json")
        ledger.parent.mkdir(parents=True)
        ledger.write_text(json.dumps({"clips": {"old": {
            "finished": True, "voiceId": slot, "storedVoice": "voice_ledger",
        }}}))
        with self.assertRaisesRegex(RecorderError, "conflicts with the recorded voice"):
            stored_assignments(self.pack_dir, "es-PR", {"clip": clip}, None)
        voices = self.root / "voices.json"
        voices.write_text(json.dumps({slot: "voice_map"}))
        legacy = {**clip, "recordedVoice": "Gacrux"}
        with self.assertRaisesRegex(RecorderError, "conflicts with the recorded voice"):
            stored_assignments(self.pack_dir, "es-PR", {"clip": legacy}, voices)
        ledger.unlink()
        with self.assertRaisesRegex(RecorderError, "conflicts with the recorded voice"):
            stored_assignments(self.pack_dir, "es-PR", {"clip": legacy}, voices, {slot: "voice_override"})

    def test_real_spanish_wave1_dry_run_keeps_legacy_abuela_recordings(self):
        status, out, err = self.run_cli(
            "--pack", "es", "--wave", "wave1_a1", "--dry-run", root=cli.REPO,
        )
        self.assertEqual((status, err), (0, ""))
        pack = load_pack(cli.REPO, "es")
        pending = sum(
            "recordedVoice" not in clip for clip in pack.data["clips"].values()
            if clip["metadata"].get("wave") == 1
        )
        self.assertIn(f"es wave1_a1 (standard): {pending} pending clips,", out)
        self.assertIn(
            "abuela recordings with Gacrux: 291 existing, "
            "0 scheduled for retake with voice_470806xpb2y3, 291 kept with Gacrux.",
            out,
        )

    def test_override_validates_aliases_pack_membership_and_cross_speaker_uniqueness(self):
        for value in ("papa=Algieba", "papa=", "papa=voice_1,", "papa=voice_1,papa=voice_2"):
            with self.subTest(value=value), redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                self.run_cli("--voice-override", value, "--dry-run")
        for name in ("unknown", "abuela", "papa__fr-FR"):
            with self.subTest(name=name):
                self.assertIn("Unknown speaker or voice slot", self.run_cli(
                    "--voice-override", f"{name}=voice_1", "--dry-run",
                )[2])
        self.assertIn("conflicts with the recorded voice", self.run_cli(
            "--voice-override", "papa=voice_1,papa__es-PR=voice_2", "--dry-run",
        )[2])
        self.assertIn("Duplicate Gemini voice", self.run_cli(
            "--voice-override", "papa=voice_1,mama=voice_1", "--dry-run",
        )[2])
        status, out, err = self.run_cli(
            "--voice-override", "papa=voice_1,papa__es-PR=voice_1", "--voice-override",
            "mama=voice_2", "--dry-run",
        )
        self.assertEqual((status, err), (0, ""))
        self.assertIn("papa (papa__es-PR): voice_1", out)
        self.assertIn("mama (mama__es-PR): voice_2", out)

    def test_override_still_resumes_and_is_applied_to_requests_under_lock(self):
        self.edit_manifest(lambda d: d["clips"]["first"].update(recordedVoice="Algieba"))
        self.output("first").parent.mkdir(parents=True)
        self.output("first").write_bytes(b"old audio")
        args = ("--speakers", "papa", "--voice-override", "papa=voice_upgrade")
        with self.offline() as (http, _):
            status, out, err = self.run_cli(*args)
        self.assertEqual((status, err), (0, ""))
        self.assertIn("0 pending clips, 1 skipped", out)
        self.assertIn("1 existing, 0 scheduled for retake with voice_upgrade, 1 kept with Algieba", out)
        self.assertFalse(http.requests)
        self.assertEqual(self.output("first").read_bytes(), b"old audio")
        with self.offline((200, reply())) as (http, _):
            status, _, err = self.run_cli(*args, "--no-resume")
        self.assertEqual((status, err), (0, ""))
        payload = json.loads(http.requests[0][3])
        self.assertEqual(payload["generationConfig"]["speechConfig"]["voiceConfig"], {"voice": "voice_upgrade"})
        self.assertEqual(self.data()["clips"]["first"]["recordedVoice"], "voice_upgrade")
        self.assertEqual(self.output("first").read_bytes(), MP3)

    def test_dry_run_discloses_old_voice_after_new_lines_have_been_recorded(self):
        take_two = "voice_470806xpb2y3"

        def set_cast(data):
            for clip_id, voice in (("third", "Gacrux"), ("first", take_two), ("second", "Gacrux")):
                data["clips"][clip_id].update(speakerId="abuela", voiceId="abuela__es-PR", recordedVoice=voice)

        self.edit_manifest(set_cast)
        self.output("third").parent.mkdir(parents=True)
        for clip_id in ("third", "first", "second"):
            self.output(clip_id).write_bytes(b"recorded audio")
        args = ("--speakers", "abuela", "--dry-run")
        status, out, err = self.run_cli(*args)
        self.assertEqual((status, err), (0, ""))
        self.assertIn("0 pending clips, 3 skipped", out)
        self.assertIn(f"2 existing, 0 scheduled for retake with {take_two}, 2 kept with Gacrux", out)
        status, out, err = self.run_cli(*args, "--no-resume", "--limit", "1")
        self.assertEqual((status, err), (0, ""))
        self.assertIn(f"2 existing, 1 scheduled for retake with {take_two}, 1 kept with Gacrux", out)

    def test_unaffordable_full_wave_makes_zero_calls(self):
        self.make_pack("es", amount=0.2962, count=860)
        self.edit_manifest(lambda d: d["clips"]["third"]["metadata"].update(dur=2800))
        with self.offline() as (http, _):
            code, _, err = self.run_cli()
        self.assertEqual(code, 1)
        self.assertIn("$1.00 cap: estimated standard cost", err)
        self.assertFalse(http.requests)
        self.assertEqual(self.data()["ttsCallsExecuted"], 860)

    def test_explicit_cast_does_not_fill_missing_slots_with_prebuilt_voices(self):
        voices = self.root / "voices.json"
        voices.write_text(json.dumps({"mama__es-PR": "voice_mama1"}))
        with self.offline():
            self.assertIn("Missing stored voices for papa__es-PR", self.run_cli("--voices", str(voices))[2])

    def test_long_batch_waits_for_completion_in_one_invocation(self):
        client = rest.Gemini(API_KEY, sleep=lambda _: None)
        replies = [{"done": False}] * 121 + [{"done": True}]
        with patch.object(client, "with_retries", side_effect=replies) as get:
            self.assertTrue(client.poll_batch("batches/test")["done"])
        self.assertEqual(get.call_count, 122)
        self.assertTrue(all(call.args == ("GET", "batches/test") for call in get.call_args_list))

    def test_python_pricing_matches_dart_plan(self):
        source = (Path(cli.__file__).parent / "plan.dart").read_text()
        for (route, year), (inp, out) in PRICES.items():
            self.assertIn(f"const {route}{year} = Price({inp}, {out});", source)
        self.assertEqual(CAP, Decimal("1.00"))
        self.assertIn(f"approvedCapUsd = {CAP};", source)
        self.assertIn("audioTokensPerSecond = 25;", source)

    def test_dry_run_is_read_only_and_applies_resume_before_limit(self):
        recorded = self.output("third")
        recorded.parent.mkdir(parents=True)
        recorded.write_bytes(b"old")
        self.output("second").touch()
        before = {p: p.read_bytes() for p in self.root.rglob("*") if p.is_file()}
        with patch.object(cli, "os", wraps=cli.os) as mock_os:
            mock_os.environ.get.side_effect = AssertionError("dry run read the API key")
            code, out, err = self.run_cli("--speakers", "mama", "--limit", "1", "--dry-run", "--batch")
        self.assertEqual((code, err), (0, ""))
        self.assertIn("1 pending clips, 1 skipped", out)
        self.assertIn("Duration: 2.00 seconds. Distinct voices: 1", out)
        self.assertIn("2026 batch: $0.000228", out)
        self.assertIn("content/town/es/audio/es-PR/second.mp3", out)
        self.assertNotIn("third.mp3", out)
        self.assertNotIn("later.mp3", out)
        self.assertEqual(before, {p: p.read_bytes() for p in self.root.rglob("*") if p.is_file()})
        _, out, _ = self.run_cli("--wave", "all", "--no-resume", "--dry-run")
        self.assertLess(out.index("third.mp3"), out.index("first.mp3"))
        self.assertIn("later.mp3", out)

    def test_wave2_is_rejected_before_dependencies(self):
        with patch.object(cli, "find_ffmpeg") as ffmpeg:
            status, _, err = self.run_cli("--wave", "all")
        self.assertEqual(status, 1)
        self.assertIn("approved for Wave 1", err)
        ffmpeg.assert_not_called()

    def test_missing_key_and_ffmpeg_fail_before_writes_or_calls(self):
        with patch.dict("os.environ", {}, clear=True):
            self.assertIn("GEMINI_API_KEY", self.run_cli()[2])
        with patch.dict("os.environ", {"GEMINI_API_KEY": API_KEY}), patch.object(
            rest.shutil, "which", return_value=None,
        ):
            self.assertIn("ffmpeg", self.run_cli()[2])
        self.assertFalse((self.town / ".town-audio.lock").exists())
        self.assertEqual(self.data()["ttsCallsExecuted"], 0)

    def test_missing_ffprobe_stops_before_request(self):
        with self.offline() as (http, _), patch.object(
            rest.shutil, "which", side_effect={"ffmpeg": "/mock/ffmpeg"}.get,
        ):
            self.assertIn("ffprobe", self.run_cli("--limit", "1")[2])
            self.assertFalse(http.requests)
        self.assertFalse(self.state.exists())

    def test_unsafe_output_paths_and_duplicates_fail_even_outside_filter(self):
        invalid = (
            "../outside.mp3", "/outside.mp3", "audio/es-PR/../outside.mp3",
            "audio/es-PR/clip.wav", "audio/es-PR/./clip.mp3", "audio/es-PR/x\\clip.mp3",
            "audio/es-PR/third.mp3", "audio/es-PR/THIRD.mp3",
        )
        for path in invalid:
            with self.subTest(path=path):
                self.edit_manifest(lambda d: d["clips"]["later"].update(path=path))
                self.assertEqual(self.run_cli("--dry-run", "--speakers", "papa")[0], 1)
        self.assertFalse((self.town / ".town-audio.lock").exists())

    def test_symlinks_are_refused_in_pack_manifest_audio_and_target(self):
        outside = self.root / "outside"
        outside.mkdir()
        audio = self.pack_dir / "audio"
        audio.symlink_to(outside, target_is_directory=True)
        self.assertIn("Unsafe path", self.run_cli("--dry-run")[2])
        audio.unlink()
        target = self.output("third")
        target.parent.mkdir(parents=True)
        target.symlink_to(outside / "nonexistent.mp3")
        self.assertIn("Unsafe path", self.run_cli("--dry-run")[2])
        target.unlink()
        self.manifest.rename(outside / "linked.json")
        self.manifest.symlink_to(outside / "linked.json")
        self.assertIn("Unsafe path", self.run_cli("--dry-run")[2])
        self.pack_dir.rename(outside / "pack")
        self.pack_dir.symlink_to(outside / "pack", target_is_directory=True)
        self.assertIn("Unsafe path", self.run_cli("--dry-run")[2])
        self.assertFalse((outside / "nonexistent.mp3").exists())

    def test_rejects_pack_traversal_voice_alias_and_duplicate_json_key(self):
        with self.assertRaisesRegex(RecorderError, "Unknown Town pack"):
            load_pack(self.root, "../es")
        self.edit_manifest(lambda d: d["clips"]["later"].update(voiceId="papa__es-PR"))
        self.assertIn("aliased voice", self.run_cli("--dry-run")[2])
        self.make_pack("es")
        with patch.dict("town_audio_plan.VOICES", {"papa": ("voice_thlgpp3y3u7y", "Calm baritone.")}):
            self.assertIn("Duplicate Gemini voice", self.run_cli("--dry-run")[2])
        text = self.manifest.read_text(encoding="utf-8")
        self.manifest.write_text(text.replace('"clips":', '"ttsCallsExecuted": 0, "clips":'))
        self.assertIn("Duplicate JSON key", self.run_cli("--dry-run")[2])

    def test_standard_retry_audio_pipeline_and_usage_counters(self):
        self.make_pack("es", amount=0.009, count=4)
        with self.offline((429, {}), (503, {}), (200, reply())) as (http, encode):
            code, _, err = self.run_cli("--limit", "1")
        self.assertEqual((code, err), (0, ""))
        self.assertEqual(len(http.requests), 3)
        for host, method, path, body, headers, timeout in http.requests:
            self.assertEqual((host, method, path, timeout), (
                "generativelanguage.googleapis.com", "POST", f"{MODEL_PATH}:generateContent", 60,
            ))
            self.assertEqual(headers["x-goog-api-key"], API_KEY)
            self.assertNotIn(API_KEY, path)
            request = json.loads(body)
            part = request["contents"][0]["parts"][0]
            self.assertEqual(part["text"], self.data()["clips"]["third"]["text"])
            self.assertIn("Patient and slow", part["speechMetadata"]["style"])
            self.assertIn("Puerto Rican Spanish", part["speechMetadata"]["style"])
            self.assertNotIn("A1 Gentle Slow", part["speechMetadata"]["style"])
            self.assertEqual(request["generationConfig"]["speechConfig"]["voiceConfig"], {
                "voice": "voice_thlgpp3y3u7y",
            })
        args, kwargs = encode.call_args_list[1]
        self.assertEqual(kwargs["input"], PCM)
        self.assertIn("libmp3lame", args[0])
        self.assertIn("24000", args[0])
        self.assertIn("48k", args[0])
        self.assertEqual(self.output("third").read_bytes(), MP3)
        self.assertEqual(self.data()["clips"]["third"]["metadata"],
                         {"dur": 3.457, "estimatedDur": 2, "tok": 10, "wave": 1})
        self.assertNotIn("estimatedDur", self.data()["clips"]["first"]["metadata"])
        self.assertEqual(self.data()["ttsCallsExecuted"], 5)
        self.assertAlmostEqual(self.data()["costEstimate"]["amountSpentUsd"], 0.0095075)
        self.assertAlmostEqual(
            self.data()["costEstimate"]["waves"]["wave1_a1"]["amountSpentUsd"], 0.0095075,
        )
        self.assertEqual(self.data()["costEstimate"]["waves"]["wave2_a2"]["amountSpentUsd"], 0)
        with self.offline() as (http, _):
            self.assertEqual(self.run_cli("--limit", "1", "--speakers", "mama", "--dry-run")[0], 0)
            self.assertFalse(http.requests)

    def test_retake_updates_playback_duration_and_keeps_original_estimate_and_price(self):
        args = ("--speakers", "papa", "--no-resume")
        plan = self.run_cli(*args, "--dry-run")
        for output, expected in ((b"3.456789", 3.457), (b"1.2344", 1.234)):
            with self.offline((200, reply()), probe_output=output):
                status, _, err = self.run_cli(*args)
            self.assertEqual((status, err), (0, ""))
            clip = self.data()["clips"]["first"]
            self.assertEqual(clip["recordedVoice"], "Algieba")
            self.assertEqual(clip["metadata"]["estimatedDur"], 2)
            self.assertEqual(clip["metadata"]["dur"], expected)
            self.assertEqual(self.run_cli(*args, "--dry-run"), plan)
        self.assertEqual(self.data()["ttsCallsExecuted"], 2)

    def test_bad_probe_preserves_previous_take_and_retries_cached_response(self):
        target = self.output("first")
        target.parent.mkdir(parents=True)
        target.write_bytes(b"previous take")
        before = self.manifest.read_bytes()
        args = ("--speakers", "papa", "--no-resume")
        for index, output in enumerate((b"N/A", b"nan", b"inf", b"-1", b"0", b"0.0001")):
            responses = [(200, reply())] if index == 0 else []
            with self.subTest(output=output), self.offline(*responses, probe_output=output) as (http, _):
                status, _, err = self.run_cli(*args)
                self.assertEqual(status, 1)
                self.assertIn("MP3 duration", err)
                self.assertEqual(len(http.requests), len(responses))
                self.assertEqual(self.manifest.read_bytes(), before)
                self.assertEqual(target.read_bytes(), b"previous take")
                state = json.loads(self.state.read_text())
                self.assertIsNone(state["commit"])
                self.assertGreater(state["heldUsd"], 0)
        with self.offline() as (http, _):
            self.assertEqual(self.run_cli(*args)[0], 0)
            self.assertFalse(http.requests)
        self.assertEqual(target.read_bytes(), MP3)
        self.assertEqual(self.data()["ttsCallsExecuted"], 1)

    def test_bounded_retry_and_shared_start_spacing(self):
        with self.offline((503, {}), (503, {}), (503, {})) as (http, _):
            self.assertIn("503", self.run_cli("--limit", "1")[2])
            self.assertEqual(len(http.requests), 3)
        self.assertEqual(json.loads(self.state.read_text())["heldUsd"], 0)
        ticks = [10.0]

        def sleep(value):
            ticks[0] += value

        clock = lambda: ticks[0]
        throttle = rest.Throttle(interval=0.5, clock=clock, sleep=sleep)
        starts = []
        for _ in range(4):
            throttle.wait()
            starts.append(clock())
        self.assertEqual(starts, [10.0, 10.5, 11.0, 11.5])

    def test_ambiguous_standard_timeout_is_not_resent(self):
        with self.offline(TimeoutError()):
            self.assertEqual(self.run_cli("--limit", "1")[0], 1)
        with self.offline() as (http, _):
            self.assertIn("Unknown result", self.run_cli("--limit", "1")[2])
            self.assertFalse(http.requests)
        self.assertEqual(self.data()["ttsCallsExecuted"], 0)
        self.assertGreater(json.loads(self.state.read_text())["heldUsd"], 0)

    def test_wav_validation_truncation_empty_and_invalid_usage(self):
        self.assertEqual(rest.decode_audio(reply(wav_bytes(), "audio/wav"))[1], ["-f", "wav"])
        for response in (
            reply(wav_bytes()[:-2], "audio/wav"),
            reply(b"", finish="STOP"), reply(b"odd"),
            reply(finish="MAX_TOKENS"), reply(mime="image/png"),
        ):
            with self.subTest(response=response):
                with self.assertRaises(RecorderError):
                    rest.decode_audio(response)
        invalid = reply()
        del invalid["usageMetadata"]
        with self.offline((200, invalid)):
            self.assertIn("usage metadata", self.run_cli("--limit", "1")[2])
        self.assertFalse(self.output("third").exists())
        self.assertEqual(self.data()["ttsCallsExecuted"], 0)
        self.assertGreater(json.loads(self.state.read_text())["heldUsd"], 0)

    def test_corrupt_audio_spend_held_but_manifest_updates_only_on_generation(self):
        with self.offline((200, reply(finish="MAX_TOKENS"))):
            self.assertIn("did not finish", self.run_cli("--limit", "1")[2])
        self.assertEqual(self.data()["ttsCallsExecuted"], 0)
        self.assertAlmostEqual(json.loads(self.state.read_text())["heldUsd"], 0.0005075)

    def test_local_ffmpeg_failure_resumes_without_regenerating(self):
        with self.offline((200, reply()), ffmpeg_error=True):
            self.assertIn("failed to encode", self.run_cli("--limit", "1")[2])
        self.assertEqual(self.data()["ttsCallsExecuted"], 0)
        self.output("second").parent.mkdir(parents=True)
        self.output("second").write_bytes(MP3)
        with self.offline() as (http, _):
            self.assertEqual(self.run_cli("--speakers", "mama", "--limit", "1")[0], 0)
            self.assertFalse(http.requests)
        self.assertEqual(self.output("third").read_bytes(), MP3)
        self.assertEqual(self.data()["ttsCallsExecuted"], 1)

    def test_interrupt_between_output_and_manifest_is_recovered_once(self):
        with self.offline((200, reply())):
            from town_audio_journal import atomic_bytes

            def fail_manifest(path, data, *args, **kwargs):
                if path == self.manifest:
                    raise OSError("interrupted manifest publication")
                return atomic_bytes(path, data, *args, **kwargs)

            with patch("town_audio_journal.atomic_bytes", side_effect=fail_manifest):
                self.assertIn("interrupted manifest", self.run_cli("--limit", "1")[2])
        self.assertEqual(self.output("third").read_bytes(), MP3)
        self.assertEqual(self.data()["ttsCallsExecuted"], 0)
        self.assertEqual(json.loads(self.state.read_text())["commit"]["dur"], 3.457)
        with self.offline() as (http, commands):
            # Both clips for this filter have an MP3 after recovery.
            self.output("second").write_bytes(MP3)
            self.assertEqual(self.run_cli("--speakers", "mama")[0], 0)
            self.assertFalse(http.requests)
            self.assertEqual(commands.call_count, 1)  # ffmpeg preflight only
        self.assertEqual(self.data()["clips"]["third"]["metadata"],
                         {"dur": 3.457, "estimatedDur": 2, "tok": 10, "wave": 1})
        self.assertEqual(self.data()["ttsCallsExecuted"], 1)
        self.assertIsNone(Journal(self.town, load_pack(self.root, "es")).recover_commit())

    def test_interrupt_after_manifest_replace_does_not_double_count(self):
        with self.offline((200, reply())), patch.object(
            Journal, "finish", side_effect=OSError("interrupted cleanup"),
        ):
            self.assertIn("interrupted cleanup", self.run_cli("--limit", "1")[2])
        self.assertEqual(self.data()["ttsCallsExecuted"], 1)
        published = self.manifest.read_bytes()
        self.output("second").write_bytes(MP3)
        with self.offline() as (http, _):
            self.assertEqual(self.run_cli("--speakers", "mama")[0], 0)
            self.assertFalse(http.requests)
        self.assertEqual(self.data()["ttsCallsExecuted"], 1)
        self.assertEqual(self.manifest.read_bytes(), published)
        self.assertEqual(json.loads(self.state.read_text())["heldUsd"], 0)

    def test_old_commit_without_duration_repairs_published_manifest_once(self):
        with self.offline((200, reply())), patch.object(
            Journal, "finish", side_effect=OSError("interrupted cleanup"),
        ):
            self.assertIn("interrupted cleanup", self.run_cli("--limit", "1")[2])
        # A pre-duration journal could already have published the voice and counters.
        state = json.loads(self.state.read_text())
        del state["commit"]["dur"]
        self.state.write_text(json.dumps(state))
        self.edit_manifest(lambda d: d["clips"]["third"].update(metadata={"dur": 2, "tok": 10, "wave": 1}))
        probe = Mock(return_value=1.2349)
        journal = Journal(self.town, load_pack(self.root, "es"), duration_probe=probe)
        self.assertEqual(journal.recover_commit(), "third")
        self.assertIsNone(journal.recover_commit())
        probe.assert_called_once_with(self.output("third"))
        self.assertEqual(self.data()["clips"]["third"]["metadata"],
                         {"dur": 1.235, "estimatedDur": 2, "tok": 10, "wave": 1})
        self.assertEqual(self.data()["ttsCallsExecuted"], 1)

    def test_batch_real_rest_shape_and_out_of_order_metadata(self):
        batch = batch_result(("first", {"response": reply()}), ("third", {"response": reply()}))
        with self.offline((200, {"name": "batches/alpha"}), (200, {"done": False}), (200, batch)) as (
            http, _,
        ):
            code, _, err = self.run_cli("--batch", "--limit", "2")
        self.assertEqual((code, err), (0, ""))
        self.assertEqual([r[1:3] for r in http.requests], [
            ("POST", f"{MODEL_PATH}:batchGenerateContent"),
            ("GET", "/v1beta/batches/alpha"), ("GET", "/v1beta/batches/alpha"),
        ])
        request = json.loads(http.requests[0][3])
        items = request["batch"]["inputConfig"]["requests"]["requests"]
        self.assertEqual([r["metadata"]["key"] for r in items], ["third", "first"])
        self.assertIn("contents", items[0]["request"])
        self.assertTrue(self.output("third").exists() and self.output("first").exists())
        self.assertEqual(self.data()["ttsCallsExecuted"], 2)
        self.assertAlmostEqual(self.data()["costEstimate"]["amountSpentUsd"], 0.0005075)

    def test_batch_poll_resume_partial_progress_and_zero_duplicate_counts(self):
        with self.offline(
            (200, {"name": "batches/alpha"}), TimeoutError(), TimeoutError(), TimeoutError(),
        ):
            self.assertEqual(self.run_cli("--batch", "--limit", "2")[0], 1)
        self.assertEqual(json.loads(self.state.read_text())["batch"]["name"], "batches/alpha")
        partial = batch_result(("third", {"response": reply()}))
        with self.offline((200, partial)) as (http, _):
            self.assertIn("Unknown result for first", self.run_cli("--batch")[2])
            self.assertEqual([r[1] for r in http.requests], ["GET"])
        self.assertEqual(self.data()["ttsCallsExecuted"], 1)
        complete = batch_result(("first", {"response": reply()}), ("third", {"response": reply()}))
        with self.offline((200, complete)) as (http, _):
            self.assertEqual(self.run_cli("--batch", "--speakers", "papa")[0], 0)
            self.assertEqual([r[1] for r in http.requests], ["GET"])
        self.assertEqual(self.data()["ttsCallsExecuted"], 2)
        self.assertIsNone(json.loads(self.state.read_text())["batch"])

    def test_batch_item_rejection_keeps_successes(self):
        batch = batch_result(("first", {"error": {"code": 8}}), ("third", {"response": reply()}))
        with self.offline((200, {"name": "batches/alpha"}), (200, batch)):
            self.assertIn("rejected first", self.run_cli("--batch", "--limit", "2")[2])
        self.assertEqual(self.data()["ttsCallsExecuted"], 1)
        self.assertTrue(self.output("third").exists())
        self.assertFalse(self.output("first").exists())
        self.assertEqual(json.loads(self.state.read_text())["heldUsd"], 0)

    def test_ambiguous_batch_post_is_never_retried(self):
        with self.offline((503, {})) as (http, _):
            self.assertIn("503", self.run_cli("--batch", "--limit", "1")[2])
            self.assertEqual(len(http.requests), 1)
        with self.offline() as (http, _):
            self.assertIn("unknown outcome", self.run_cli("--batch", "--limit", "1")[2])
            self.assertFalse(http.requests)
        self.assertEqual(self.data()["ttsCallsExecuted"], 0)

    def test_budget_counts_prior_dart_and_other_packs_and_refuses_unsettled_dart(self):
        self.make_pack("fr", amount=0.1)
        ledger = self.output("third").with_name("recordings.json")
        ledger.parent.mkdir(parents=True)
        ledger.write_text(json.dumps({"totalUsd": 0.897, "clips": {"old": {"usd": 0.897}}}))
        with self.offline() as (http, _):
            code, _, err = self.run_cli("--batch", "--limit", "1")
        self.assertEqual(code, 1)
        self.assertIn("$1.00 cap: insufficient unreserved budget", err)
        self.assertFalse(http.requests)
        ledger.with_suffix(".json.pending").write_text("unfinished")
        with self.offline():
            self.assertIn("Unsettled Dart", self.run_cli("--batch", "--limit", "1")[2])

    def test_batch_can_spend_up_to_the_cap_with_prior_wave1_spend(self):
        prior = Decimal("0.2962")
        self.make_pack("es", amount=float(prior), count=860)
        clip = load_pack(self.root, "es").clips["third"]
        reservation = rest.reservation_cost(clip, "batch", 2026)
        other_spend = Decimal("1.00") - prior - reservation
        self.make_pack("fr", amount=float(other_spend))

        response = reply()
        response["usageMetadata"].update(
            promptTokenCount=len(rest.json_bytes(rest.request_body(clip))),
            candidatesTokenCount=MAX_OUTPUT_TOKENS, thoughtsTokenCount=0,
        )
        result = batch_result(("third", {"response": response}))
        with self.offline((200, {"name": "batches/alpha"}), (200, result)) as (http, _):
            code, _, err = self.run_cli("--batch", "--limit", "1")
        self.assertEqual((code, err), (0, ""))
        self.assertEqual([request[1] for request in http.requests], ["POST", "GET"])
        data = self.data()
        self.assertEqual(data["ttsCallsExecuted"], 861)
        wave1_spend = data["costEstimate"]["waves"]["wave1_a1"]["amountSpentUsd"]
        self.assertEqual(Decimal(str(wave1_spend)) + other_spend, Decimal("1.00"))

    def test_batch_adapts_chunk_to_cap_then_releases_unused_reservations(self):
        self.make_pack("es", amount=0.99, count=500)
        first = batch_result(("third", {"response": reply()}), ("first", {"response": reply()}))
        second = batch_result(("second", {"response": reply()}), name="batches/beta")
        with self.offline(
            (200, {"name": "batches/alpha"}), (200, first),
            (200, {"name": "batches/beta"}), (200, second),
        ) as (http, _):
            self.assertEqual(self.run_cli("--batch")[0], 0)
        posts = [json.loads(r[3]) for r in http.requests if r[1] == "POST"]
        self.assertEqual([len(p["batch"]["inputConfig"]["requests"]["requests"]) for p in posts], [2, 1])
        self.assertEqual(self.data()["ttsCallsExecuted"], 503)
        self.assertAlmostEqual(self.data()["costEstimate"]["amountSpentUsd"], 0.99076125)

    def test_standard_stops_before_an_additional_worst_case_bill(self):
        self.make_pack("es", amount=0.99)
        response = reply()
        response["usageMetadata"].update(candidatesTokenCount=MAX_OUTPUT_TOKENS, thoughtsTokenCount=0)
        with self.offline((200, response)) as (http, _):
            code, _, err = self.run_cli()
        self.assertEqual(code, 1)
        self.assertIn("$1.00 cap: insufficient unreserved budget for first", err)
        self.assertEqual(len(http.requests), 1)
        self.assertEqual(self.data()["ttsCallsExecuted"], 1)
        self.assertAlmostEqual(self.data()["costEstimate"]["amountSpentUsd"], 0.9992285)

    def test_proof_pack_uses_locked_nadia_voice(self):
        manifest = self.make_pack("ar")
        with self.offline((200, reply(wav_bytes(), "audio/wav"))) as (http, _):
            self.assertEqual(self.run_cli("--pack", "ar")[0], 0)
        request = json.loads(http.requests[0][3])
        self.assertEqual(request["generationConfig"]["speechConfig"]["voiceConfig"], {
            "voice": "voice_8sux89qs7ga5",
        })
        self.assertIn("Egyptian Arabic", request["contents"][0]["parts"][0]["speechMetadata"]["style"])
        self.assertEqual(json.loads(manifest.read_text())["ttsCallsExecuted"], 1)

    def test_lock_excludes_a_parallel_process(self):
        module_path = str(Path(cli.__file__).parent)
        script = (
            "import sys; from pathlib import Path; sys.path.insert(0, sys.argv[1]); "
            "from town_audio_journal import Journal, manifest_bytes, recording_lock; "
            "with_lock = recording_lock(Path(sys.argv[2])); with_lock.__enter__()"
        )
        with recording_lock(self.town):
            result = subprocess.check_output  # subprocess.run is mocked for ffmpeg.
            with self.assertRaises(subprocess.CalledProcessError) as caught:
                with patch.object(subprocess, "run", new=REAL_RUN):
                    result([sys.executable, "-B", "-c", script, module_path, self.town], stderr=subprocess.STDOUT)
            self.assertIn(b"Another Town audio recorder", caught.exception.output)


REAL_RUN = subprocess.run

if __name__ == "__main__":
    unittest.main()
