# Coquí Speech Accuracy Test Harness (Go/No-Go Gate #3)

Pure Dart evaluation harness for verifying whether platform speech recognition
(`speech_to_text` on Android/iOS and Web Speech on Chrome/Safari) meets Gate #3
accuracy thresholds before committing to platform speech vs. switching to an
on-device recognizer (~40–50 MB + new third-party package).

**Zero paid APIs & local scoring:** all scoring (`score.dart`) runs 100% locally
in Dart stdlib with zero network or paid API calls. `capture_bench.html` is a
self-contained static HTML page (no CDN, no external scripts, zero paid APIs);
note that browser `SpeechRecognition` (such as Chrome) may route audio through
the browser's built-in speech service.

## Gate #3 Pass / Fail Criteria

- **False accept rate:** `<= 5.0%` (`falseAccepts / (wrongItemTrials + unintelligibleTrials)`)
- **True accept rate:** `>= 85.0%` (`trueAccepts / targetTrials`)
- **Required platforms:** `android` and `ios` must both be present and passing
  (non-required platforms like `chrome` or `safari` emit advisory warnings if
  they fail or are incomplete).
- **Strict top-1 evaluation:** only `alternatives.first` is evaluated
  (`alternatives[1..]` are ignored).
- **Confidence gating:** `null` / missing confidence ratings (e.g. Android Chrome
  or iOS Safari reporting `0.0`) do not reject a transcript; positive ratings
  below `minConfidence` (default `0.35`) map to `unrecognized`.

## Quick Start (from `coqui/`)

Run unit tests:

```bash
dart test tool/test/speech_eval_test.dart
```

Print the live device capture checklist:

```bash
dart run tool/speech_eval/score.dart --print-checklist
```

Score recorded session JSON files:

```bash
dart run tool/speech_eval/score.dart session_android.json session_ios.json
```

Write both Markdown and JSON scorecards and fail with exit code `1` on NO-GO:

```bash
dart run tool/speech_eval/score.dart \
  --format both \
  --out-md scorecard.md \
  --out-json scorecard.json \
  --exit-on-fail \
  tool/test/fixtures/speech_eval/pass_android_ios.json
```

## Live Device Capture Workflow

1. **Web browsers (`capture_bench.html`):**
   Serve `tool/speech_eval/capture_bench.html` locally (for example with
   `python3 -m http.server` inside `tool/speech_eval/`), open on Android Chrome
   or iOS Safari, select `platform` and `locale`, complete the 32 prompts, and
   download the Schema v1 session JSON.
2. **Native Android APK / iOS (`PhoneSpeech` / `dev_speech`):**
   Run `packages/core/coqui_platform/tool/dev_main.dart` or the debug app on
   physical Android and iOS devices, recording each `SpeechResult` (`alternatives`,
   `confidence`, `hasConfidenceRating`, `error`, `msToSound`) into a Schema v1
   session JSON.
3. **Score & log result on GitHub Issue `#533`:**
   Run `score.dart` on the Android and iOS captures and post the Markdown
   scorecard summary and final Gate #3 verdict (`GO` vs `NO-GO`) on `#533`.
