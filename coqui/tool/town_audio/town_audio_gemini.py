"""Gemini REST requests and audio decoding. No network work at import time."""

import base64
import binascii
import http.client
import io
import json
import re
import shutil
import subprocess
import threading
import time
import wave

from town_audio_plan import MAX_OUTPUT_TOKENS, MODEL, RecorderError, cost, json_bytes

GOOGLE_HOST = "generativelanguage.googleapis.com"
BATCH_NAME = re.compile(r"batches/[A-Za-z0-9_-]+")
TRANSIENT = {429, 503}
GET_TRANSIENT = TRANSIENT | {500, 502, 504}
BACKOFF = (2, 5)
RATE_LIMIT_BACKOFF = (5, 15, 30, 60)
MAX_RESPONSE_BYTES = 64 * 1024 * 1024


def request_body(clip):
    if clip.voice is None:
        raise RecorderError(f"No Gemini voice assigned to {clip.voice_id}")
    voice = (
        {"voice": clip.voice} if clip.voice.startswith("voice_")
        else {"prebuiltVoiceConfig": {"voiceName": clip.voice}}
    )
    return {
        "contents": [{
            "role": "user",
            "parts": [{"text": clip.text, "speechMetadata": {"style": clip.style}}],
        }],
        "generationConfig": {
            "responseModalities": ["AUDIO"],
            "maxOutputTokens": MAX_OUTPUT_TOKENS,
            "speechConfig": {"voiceConfig": voice},
        },
    }


def reservation_cost(clip, route, year):
    # As in plan.dart, bound input tokens by the request's UTF-8 byte count.
    return cost(route, year, len(json_bytes(request_body(clip))), MAX_OUTPUT_TOKENS)


def usage_cost(response, route, year):
    usage = response.get("usageMetadata")
    if not isinstance(usage, dict):
        raise RecorderError("Gemini response lacks usage metadata")
    prompt = usage.get("promptTokenCount")
    audio = usage.get("candidatesTokenCount")
    thoughts = usage.get("thoughtsTokenCount", 0)
    if any(type(value) is not int or value < 0 for value in (prompt, audio, thoughts)):
        raise RecorderError("Gemini response lacks usable token counts")
    return cost(route, year, prompt, audio + thoughts), audio + thoughts


class AmbiguousRequest(RecorderError):
    """A request outcome is unknown, so resubmitting a paid POST is unsafe."""


class HttpFailure(RecorderError):
    def __init__(self, status, retry_after, detail=""):
        super().__init__(f"Gemini returned HTTP {status}")
        self.status = status
        self.retry_after = retry_after
        self.detail = detail


def rejection_detail(data):
    try:
        decoded = json.loads(data)
    except ValueError:
        return data.decode("utf-8", errors="replace").strip()
    error = decoded.get("error", decoded) if isinstance(decoded, dict) else decoded
    if isinstance(error, dict):
        return " ".join(str(error[key]) for key in ("message", "details") if error.get(key)).strip()
    return str(error).strip() if error else ""


def retry_after_seconds(header, maximum):
    header = (header or "").strip()
    if not re.fullmatch(r"[0-9]+", header):
        return 0
    digits = header.lstrip("0")
    if len(digits) > len(str(maximum)):
        return maximum
    return min(int(digits or "0"), maximum)


class Throttle:
    """Space all request starts, including retries, across shared workers."""

    def __init__(self, interval=4.0, clock=time.monotonic, sleep=time.sleep):
        self.interval = interval
        self.clock = clock
        self.sleep = sleep
        self.next_start = 0
        self.lock = threading.Lock()

    def wait(self):
        with self.lock:
            delay = self.next_start - self.clock()
            if delay > 0:
                self.sleep(delay)
            self.next_start = self.clock() + self.interval


class Gemini:
    def __init__(self, key, throttle=None, sleep=time.sleep):
        self.key = key
        self.throttle = throttle or Throttle(sleep=sleep)
        self.sleep = sleep

    def request(self, method, resource, payload=None):
        self.throttle.wait()
        connection = http.client.HTTPSConnection(GOOGLE_HOST, timeout=60)
        try:
            headers = {"x-goog-api-key": self.key, "content-type": "application/json"}
            body = json_bytes(payload) if payload is not None else None
            connection.request(method, f"/v1beta/{resource}", body=body, headers=headers)
            response = connection.getresponse()
            voice_creation = method == "POST" and resource == "voices"
            if response.status != 200 and not (voice_creation and response.status == 201):
                detail = ""
                if voice_creation and response.status == 400:
                    detail = rejection_detail(response.read(8192))
                raise HttpFailure(response.status, response.getheader("Retry-After"), detail)
            data = response.read(MAX_RESPONSE_BYTES + 1)
            if len(data) > MAX_RESPONSE_BYTES or (
                response.length is not None and response.length != 0
            ):
                raise AmbiguousRequest("Gemini returned an oversized or incomplete response")
            decoded = json.loads(data)
            if not isinstance(decoded, dict):
                raise AmbiguousRequest("Gemini returned a response with an unexpected shape")
            return decoded
        except (OSError, http.client.HTTPException, ValueError) as exc:
            raise AmbiguousRequest("Gemini did not return a complete JSON response") from exc
        finally:
            connection.close()

    def with_retries(self, method, resource, payload=None):
        short_delays = iter(BACKOFF)
        rate_limit_delays = iter(RATE_LIMIT_BACKOFF)
        transient = GET_TRANSIENT if method == "GET" else TRANSIENT
        while True:
            try:
                return self.request(method, resource, payload)
            except AmbiguousRequest:
                if method != "GET":
                    raise
                delay = next(short_delays, None)
                if delay is None:
                    raise
            except HttpFailure as exc:
                if exc.status not in transient:
                    raise
                rate_limited = exc.status == 429
                delay = next(rate_limit_delays if rate_limited else short_delays, None)
                if delay is None:
                    raise
                delay = max(delay, retry_after_seconds(exc.retry_after, 120 if rate_limited else 30))
            self.sleep(delay)

    def generate(self, clip):
        return self.with_retries("POST", f"models/{MODEL}:generateContent", request_body(clip))

    def start_batch(self, display_name, clips):
        # https://ai.google.dev/gemini-api/docs/batch-api#inlined-requests
        # v1beta discovery schemas: BatchGenerateContentRequest, InlinedRequest.
        payload = {"batch": {
            "displayName": display_name,
            "inputConfig": {"requests": {"requests": [
                {"metadata": {"key": clip.id}, "request": request_body(clip)} for clip in clips
            ]}},
        }}
        operation = self.request("POST", f"models/{MODEL}:batchGenerateContent", payload)
        return batch_name(operation.get("name"))

    def poll_batch(self, name):
        # Batch jobs can take 24 hours. Keep polling the same paid operation.
        while True:
            operation = self.with_retries("GET", batch_name(name))
            if operation.get("done") is True:
                return operation
            self.sleep(30)


def batch_name(value):
    if not isinstance(value, str) or not BATCH_NAME.fullmatch(value):
        raise AmbiguousRequest("Gemini batch operation has an invalid or missing name")
    return value


def inline_results(operation, clip_ids):
    # Gemini's SDK reads GenerateContentBatch.output from Operation.metadata.
    # Discovery also allows GenerateContentBatchOutput in Operation.response.
    try:
        metadata = operation.get("metadata", {})
        output = metadata.get("output") or operation["response"]
        entries = output["inlinedResponses"]["inlinedResponses"]
    except (AttributeError, KeyError, TypeError) as exc:
        raise RecorderError("Completed batch lacks inline results") from exc
    if not isinstance(entries, list):
        raise RecorderError("Batch inline results must be a list")
    responses = {}
    for entry in entries:
        try:
            key = entry["metadata"]["key"]
        except (KeyError, TypeError) as exc:
            raise RecorderError("Batch result lacks its clip key") from exc
        if not isinstance(key, str) or key in responses or key not in clip_ids:
            raise RecorderError("Batch response contains an unknown or duplicate clip key")
        responses[key] = entry
    return responses


def decode_audio(response):
    try:
        candidate = response["candidates"][0]
        if candidate.get("finishReason") != "STOP":
            raise RecorderError("Gemini audio did not finish cleanly")
        inline = [
            part["inlineData"] for part in candidate["content"]["parts"]
            if "inlineData" in part
        ]
        mime = inline[0]["mimeType"].lower().replace(" ", "")
        if any(part["mimeType"].lower().replace(" ", "") != mime for part in inline):
            raise RecorderError("Gemini returned mixed audio formats")
        chunks = [base64.b64decode(part["data"], validate=True) for part in inline]
    except (KeyError, IndexError, TypeError, AttributeError, ValueError, binascii.Error) as exc:
        raise RecorderError("Gemini returned invalid or missing inline audio") from exc
    return decode_audio_chunks(chunks, mime)


def decode_audio_chunks(chunks, mime):
    if not chunks or not all(chunks):
        raise RecorderError("Gemini returned empty inline audio")
    mime = mime.lower().replace(" ", "")
    kind = mime.split(";", 1)[0]
    if kind in {"audio/l16", "audio/pcm"}:
        attributes = dict(re.findall(r";([^;=]+)=([^;]+)", mime))
        rate = attributes.get("rate", "24000")
        if not re.fullmatch(r"[0-9]{4,5}", rate) or not 8000 <= int(rate) <= 48000:
            raise RecorderError("Invalid PCM sample rate")
        if attributes.get("channels", "1") != "1" or any(len(chunk) % 2 for chunk in chunks):
            raise RecorderError("Gemini returned malformed 16-bit mono PCM")
        return b"".join(chunks), ["-f", "s16le", "-ar", rate, "-ac", "1"]
    if kind in {"audio/wav", "audio/x-wav", "audio/wave"} and len(chunks) == 1:
        validate_wav(chunks[0])
        return chunks[0], ["-f", "wav"]
    raise RecorderError(f"Unsupported Gemini audio format {kind!r}")


def validate_wav(audio):
    if len(audio) < 12 or int.from_bytes(audio[4:8], "little") + 8 != len(audio):
        raise RecorderError("Gemini returned a truncated WAV")
    try:
        with wave.open(io.BytesIO(audio)) as wav:
            frames = wav.getnframes()
            expected = frames * wav.getnchannels() * wav.getsampwidth()
            if not expected or len(wav.readframes(frames)) != expected:
                raise RecorderError("Gemini returned an empty or truncated WAV")
    except (EOFError, wave.Error) as exc:
        raise RecorderError("Gemini returned an invalid WAV") from exc


def find_ffmpeg():
    executable = shutil.which("ffmpeg")
    if not executable:
        raise RecorderError("ffmpeg is required on PATH")
    try:
        subprocess.run([executable, "-version"], capture_output=True, check=True, timeout=10)
    except (OSError, subprocess.SubprocessError) as exc:
        raise RecorderError("ffmpeg did not run successfully") from exc
    return executable


def encode_mp3(executable, audio, input_options):
    args = [
        executable, "-loglevel", "error", "-xerror", *input_options, "-i", "pipe:0",
        "-ac", "1", "-ar", "24000", "-c:a", "libmp3lame", "-b:a", "48k",
        "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact",
        "-f", "mp3", "pipe:1",
    ]
    try:
        result = subprocess.run(args, input=audio, capture_output=True, check=True, timeout=60)
    except (OSError, subprocess.SubprocessError) as exc:
        raise RecorderError("ffmpeg failed to encode MP3") from exc
    if not result.stdout:
        raise RecorderError("ffmpeg produced empty MP3 output")
    return result.stdout
