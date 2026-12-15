// Records the Town voices of one slice of the town with Gemini TTS.
//
// Usage, at coqui/:
//   dart run tool/make_town_audio.dart --slice day1 [--dry-run] \
//       [--pack ../content/town/es] [--voices <file.json>] \
//       [--record]
//
// Without --record (and with --dry-run) it only prints the plan and the cost:
// no network, no writes, no key needed. The same plan and cost
// are printed first in every mode. Only --record makes calls, and it needs
// GEMINI_API_KEY in the environment, a resolved cast, and ffmpeg.
// The cast comes from the pack's cast_voices.json and optional --voices map.
// The spend is capped at [approvedCapUsd]; there is no flag to
// raise it. See tool/town_audio/README.md.
//
// Exit codes: 0 done, 1 refused or stopped, 2 usage error.

import 'dart:convert';
import 'dart:io';

import 'town_audio/plan.dart';
import 'town_audio/recorder.dart';

export 'town_audio/plan.dart';
export 'town_audio/recorder.dart';

const _usage = '''
Usage: dart run tool/make_town_audio.dart --slice day1 [options]
  --slice <name>     the slice to plan (required; only "day1" exists)
  --dry-run          print the plan and cost, nothing else (the default)
  --record           really record (needs GEMINI_API_KEY, voices, ffmpeg)
  --pack <dir>       the Town pack (default ../content/town/es)
  --voices <file>    flat JSON: slot ID -> Gemini voice (per-slot override)
                     (defaults to cast_voices.json when present)
                     (mp3 files and the ledger go under the pack folder)''';

String _usd(double v) => '\$${v.toStringAsFixed(4)}';

/// The plan and the cost. The same text, byte for byte, on every run.
String describePlan(Plan plan, String packArg) {
  final b = StringBuffer();
  final buffer = plan.retakeBuffer;
  final taps = plan.clips.where((c) => c.source == ClipSource.wordTap).length;
  final s = plan.slice;
  b.writeln(
    'Town audio plan: slice ${s.id} (${s.buildingId}, ${s.timeBlock}, '
    'speaker ${s.speakerId}, level ${s.level})',
  );
  b.writeln('pack: $packArg (${plan.dialect}, model ${plan.model})');
  b.writeln('rooms: ${s.rooms.join(', ')}');
  b.writeln('events: ${(s.events.toList()..sort()).join(', ')}');
  b.writeln();
  b.writeln(
    'clips: ${plan.clips.length} ($taps word taps, '
    '${plan.clips.length - taps} lines from ${plan.speakerName})',
  );
  b.writeln('seconds: ${plan.seconds().toStringAsFixed(2)}');
  b.writeln('voices:');
  final assignments = {for (final clip in plan.clips) clip.voiceId: clip};
  plan.perVoice().forEach((slot, count) {
    final clip = assignments[slot]!;
    final speed = clip.castSpeed;
    final voice = clip.voice;
    if (speed != null) {
      b.writeln(
        '  $slot: $count | ${voice ?? 'unassigned'} | '
        '${speed.name} (${speed.multiplier}x)',
      );
    } else {
      b.writeln('  $slot: $count${voice == null ? '' : ' | $voice'}');
    }
  });
  b.writeln();
  b.writeln('id | voice | seconds | text');
  for (final c in plan.clips) {
    b.writeln(
      '${c.id} | ${c.voiceId} | ${c.seconds.toStringAsFixed(2)} | ${c.text}',
    );
  }
  b.writeln();
  b.writeln(
    "${plan.silentRuleIds.length} of ${plan.speakerName}'s matching lines have "
    'no clip yet (rendered from a template); they stay silent'
    '${plan.silentRuleIds.isEmpty ? '' : ': ${plan.silentRuleIds.join(', ')}'}',
  );
  b.writeln();
  b.writeln(
    'Cost (page 31 section 6.1; $audioTokensPerSecond audio tokens per second; '
    'the manifest tok is the input tokens of a clip)',
  );
  b.writeln(
    'The recorder uses synchronous generateContent, billed at the Standard '
    'price (retake buffer x$buffer):',
  );
  final std26 = plan.usd(standard2026);
  final std27 = plan.usd(standard2027);
  b.writeln(
    '  2026: ${_usd(std26)}  with retake buffer ${_usd(std26 * buffer)}',
  );
  b.writeln(
    '  2027: ${_usd(std27)}  with retake buffer ${_usd(std27 * buffer)}',
  );
  b.writeln(
    'Batch price, for comparison only (this tool does not use it): '
    '2026 ${_usd(plan.usd(batch2026))}, 2027 ${_usd(plan.usd(batch2027))}',
  );
  final w1 = plan.manifestWave1;
  b.writeln(
    "The manifest's estimate for the whole of Wave 1 (batch): "
    '2026 ${_usd((w1['batchUsd2026'] as num?)?.toDouble() ?? 0)}, with buffer '
    '${_usd((w1['batchWithRetakeBufferUsd2026'] as num?)?.toDouble() ?? 0)}',
  );
  // The largest request body and the output limit bound the per-call cost.
  // A legacy dry run without a voice map uses a realistic placeholder.
  final bodies = [
    for (final c in plan.clips)
      if (!plan.hasCastRegistry || c.voice != null)
        jsonEncode(requestBody(c, c.voice ?? 'voice_000000000000')),
  ]..sort((a, b) => utf8.encode(a).length.compareTo(utf8.encode(b).length));
  if (bodies.isNotEmpty) {
    b.writeln(
      'Per-call output limit: $maxOutputTokens tokens (about '
      '${maxOutputTokens ~/ audioTokensPerSecond} seconds of audio). '
      'Most one call can cost (largest request of the slice, '
      '${utf8.encode(bodies.last).length} bytes):',
    );
    b.writeln(
      '  2026: ${_usd(worstCaseUsd(bodies.last, standard2026))}  '
      '2027: ${_usd(worstCaseUsd(bodies.last, standard2027))}',
    );
    b.writeln(
      'Before every call (retries too) the run stops if the ledger total plus '
      'that would pass the cap.',
    );
  }
  b.writeln();
  b.writeln(
    'Cap: ${_usd(approvedCapUsd)} (Salim, Dec 3, 2026, for the whole of Wave 1)',
  );
  for (final (year, v) in [(2026, std26), (2027, std27)]) {
    final fits = v * buffer <= approvedCapUsd;
    b.writeln(
      '  $year: ${_usd(v * buffer)} of ${_usd(approvedCapUsd)}, '
      '${fits ? 'fits' : 'DOES NOT FIT'}',
    );
  }
  return b.toString();
}

/// The whole tool. Returns the exit code. [environment], [transport],
/// [encoder], [ffmpegCheck], [sleep] and [clock] are injectable for tests.
Future<int> runMakeTownAudio(
  List<String> args, {
  required StringSink out,
  required StringSink err,
  Map<String, String>? environment,
  Transport? transport,
  Encoder? encoder,
  Future<bool> Function()? ffmpegCheck,
  Future<void> Function(Duration)? sleep,
  DateTime Function()? clock,
}) async {
  int usageError(String why) {
    err.writeln('Error: $why');
    err.writeln(_usage);
    return 2;
  }

  String? sliceName;
  var dryRun = false;
  var doRecord = false;
  var packArg = '../content/town/es';
  String? voicesPath;
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    String? value() => i + 1 < args.length ? args[++i] : null;
    switch (a) {
      case '-h' || '--help':
        out.writeln(_usage);
        return 0;
      case '--dry-run':
        dryRun = true;
      case '--record':
        doRecord = true;
      case '--slice' || '--pack' || '--voices':
        final v = value();
        if (v == null) return usageError('$a needs a value');
        switch (a) {
          case '--slice':
            sliceName = v;
          case '--pack':
            packArg = v;
          case '--voices':
            voicesPath = v;
        }
      default:
        return usageError('unknown argument $a');
    }
  }
  if (dryRun && doRecord) {
    return usageError('--dry-run and --record cannot be used together');
  }
  if (sliceName == null) return usageError('--slice is required');
  final slice = slices[sliceName];
  if (slice == null) {
    return usageError(
      'unknown slice "$sliceName" (only ${slices.keys.join(', ')} exists)',
    );
  }

  final Plan plan;
  try {
    plan = buildPlan(packArg, slice, voicesPath: voicesPath);
  } on PlanError catch (e) {
    err.writeln('Error: $e');
    return 1;
  }
  out.write(describePlan(plan, packArg));
  if (!doRecord) {
    out.writeln();
    out.writeln('Dry run: nothing was recorded and no call was made.');
    return 0;
  }
  out.writeln();

  // --- --record: every refusal below happens before the first call ---
  int refuse(String why) {
    err.writeln('Refused: $why');
    return 1;
  }

  final key = (environment ?? Platform.environment)['GEMINI_API_KEY'];
  if (key == null || key.isEmpty) {
    return refuse('GEMINI_API_KEY is not set in the environment');
  }
  if (!plan.hasCastRegistry && voicesPath == null) {
    return refuse('--voices <file.json> is required to record');
  }
  final missing = {
    for (final c in plan.clips)
      if (c.voice == null) c.voiceId,
  }.toList()..sort();
  if (missing.isNotEmpty) {
    if (!plan.hasCastRegistry) {
      return refuse('no stored voice for: ${missing.join(', ')}');
    }
    if (plan.clips.every((c) => c.voice == null)) {
      return refuse(
        'no assigned voices for: ${missing.join(', ')}. Use --voices.',
      );
    }
    out.writeln('Skipping unassigned cast slots: ${missing.join(', ')}.');
  }
  if (!await (ffmpegCheck ?? ffmpegRuns)()) {
    return refuse('ffmpeg does not run');
  }

  try {
    return await record(
      RecordJob(
        plan: plan,
        apiKey: key,
        outDir: packArg,
        out: out,
        transport: transport ?? httpTransport,
        encoder: encoder ?? ffmpegEncode,
        sleep: sleep ?? (d) => Future<void>.delayed(d),
        now: (clock ?? DateTime.now)(),
      ),
    );
  } on LedgerError catch (e) {
    return refuse('$e');
  }
}

Future<void> main(List<String> args) async {
  exitCode = await runMakeTownAudio(args, out: stdout, err: stderr);
}
