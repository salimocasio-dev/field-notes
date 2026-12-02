import 'dart:convert';
import 'dart:io';

import 'models.dart';
import 'reporter.dart';
import 'scorer.dart';

void main(List<String> args) {
  final exitCodeValue = runScoreCli(args);
  if (exitCodeValue != 0) {
    exit(exitCodeValue);
  }
}

/// Runs the Gate #3 CLI and returns the exit code (`0`, `1`, or `2`).
int runScoreCli(List<String> args) {
  String? suitePath;
  var format = 'markdown';
  String? outMdPath;
  String? outJsonPath;
  var maxFalseAccept = 0.05;
  var minTrueAccept = 0.85;
  double? minConfidenceOverride;
  List<String> requiredPlatforms = const ['android', 'ios'];
  var requireFullSuiteCoverage = true;
  var printChecklist = false;
  var exitOnFail = false;
  final sessionPaths = <String>[];

  try {
    var i = 0;
    while (i < args.length) {
      final arg = args[i];
      switch (arg) {
        case '-h':
        case '--help':
          _printUsage();
          return 0;
        case '--print-checklist':
          printChecklist = true;
          i++;
        case '--exit-on-fail':
          exitOnFail = true;
          i++;
        case '--allow-partial-coverage':
          requireFullSuiteCoverage = false;
          i++;
        case '--suite':
          suitePath = _nextValue(args, i, '--suite');
          i += 2;
        case '--format':
          format = _nextValue(args, i, '--format').trim().toLowerCase();
          if (format != 'markdown' && format != 'json' && format != 'both') {
            throw const FormatException(
              '--format must be one of: markdown, json, both.',
            );
          }
          i += 2;
        case '--out-md':
          outMdPath = _nextValue(args, i, '--out-md');
          i += 2;
        case '--out-json':
          outJsonPath = _nextValue(args, i, '--out-json');
          i += 2;
        case '--max-false-accept':
          maxFalseAccept = _parseUnitDouble(
            _nextValue(args, i, '--max-false-accept'),
            '--max-false-accept',
          );
          i += 2;
        case '--min-true-accept':
          minTrueAccept = _parseUnitDouble(
            _nextValue(args, i, '--min-true-accept'),
            '--min-true-accept',
          );
          i += 2;
        case '--min-confidence':
          minConfidenceOverride = _parseUnitDouble(
            _nextValue(args, i, '--min-confidence'),
            '--min-confidence',
          );
          i += 2;
        case '--required-platforms':
          final raw = _nextValue(args, i, '--required-platforms').trim();
          if (raw.toLowerCase() == 'none' || raw.isEmpty) {
            requiredPlatforms = const [];
          } else {
            requiredPlatforms = [
              for (final part in raw.split(','))
                if (part.trim().isNotEmpty) part.trim().toLowerCase(),
            ];
          }
          i += 2;
        default:
          if (arg.startsWith('-')) {
            throw FormatException('Unknown flag "$arg".');
          }
          sessionPaths.add(arg);
          i++;
      }
    }

    final resolvedSuiteFile = _resolveSuiteFile(suitePath);
    if (!resolvedSuiteFile.existsSync()) {
      throw FormatException(
        'Suite file does not exist: ${resolvedSuiteFile.path}',
      );
    }
    final suiteJson = jsonDecode(resolvedSuiteFile.readAsStringSync());
    final suite = EvalSuite.fromJson(suiteJson);

    if (printChecklist) {
      stdout.writeln(renderDeviceChecklist(suite));
      return 0;
    }

    if (sessionPaths.isEmpty) {
      throw const FormatException(
        'At least one <session.json> path is required (or pass --print-checklist).',
      );
    }

    final sessions = <RecordedSession>[];
    for (final path in sessionPaths) {
      final file = File(path);
      if (!file.existsSync()) {
        throw FormatException('Session file does not exist: $path');
      }
      final raw = jsonDecode(file.readAsStringSync());
      sessions.addAll(RecordedSession.listFromJson(raw));
    }

    final thresholds = EvalThresholds(
      maxFalseAcceptRate: maxFalseAccept,
      minTrueAcceptRate: minTrueAccept,
      minConfidence: minConfidenceOverride ?? suite.defaultMinConfidence,
      requiredPlatforms: requiredPlatforms,
      requireFullSuiteCoverage: requireFullSuiteCoverage,
    );

    const scorer = SpeechEvalScorer();
    final scorecard = scorer.score(
      suite: suite,
      sessions: sessions,
      thresholds: thresholds,
    );

    final markdown = renderMarkdownScorecard(scorecard, suite: suite);
    final jsonOutput = renderJsonScorecard(scorecard);

    if (outMdPath != null) {
      final outFile = File(outMdPath);
      outFile.parent.createSync(recursive: true);
      outFile.writeAsStringSync('$markdown\n');
    }
    if (outJsonPath != null) {
      final outFile = File(outJsonPath);
      outFile.parent.createSync(recursive: true);
      outFile.writeAsStringSync('$jsonOutput\n');
    }

    switch (format) {
      case 'markdown':
        stdout.writeln(markdown);
      case 'json':
        stdout.writeln(jsonOutput);
      case 'both':
        stdout.writeln(markdown);
        stdout.writeln();
        stdout.writeln(jsonOutput);
    }

    if (exitOnFail &&
        scorecard.recommendation == GateRecommendation.noGoSwitchToOnDevice) {
      return 1;
    }
    return 0;
  } on FormatException catch (e) {
    stderr.writeln('Error: ${e.message}');
    _printUsage(toStderr: true);
    return 2;
  } on Object catch (e) {
    stderr.writeln('Error: $e');
    return 2;
  }
}

File _resolveSuiteFile(String? explicitPath) {
  if (explicitPath != null) {
    return File(explicitPath);
  }
  if (Platform.script.scheme == 'file') {
    final scriptRelative = File.fromUri(
      Platform.script.resolve('suites/es_pr_gate3.json'),
    );
    if (scriptRelative.existsSync()) {
      return scriptRelative;
    }
  }
  final candidates = [
    File('tool/speech_eval/suites/es_pr_gate3.json'),
    File('coqui/tool/speech_eval/suites/es_pr_gate3.json'),
  ];
  for (final candidate in candidates) {
    if (candidate.existsSync()) {
      return candidate;
    }
  }
  return candidates.first;
}

String _nextValue(List<String> args, int index, String flag) {
  if (index + 1 >= args.length) {
    throw FormatException('Missing value after $flag.');
  }
  return args[index + 1];
}

double _parseUnitDouble(String raw, String flag) {
  final value = double.tryParse(raw);
  if (value == null || !value.isFinite || value < 0.0 || value > 1.0) {
    throw FormatException(
      '$flag must be a finite number between 0.0 and 1.0 (got "$raw").',
    );
  }
  return value;
}

void _printUsage({bool toStderr = false}) {
  final sink = toStderr ? stderr : stdout;
  sink.writeln(
    'Usage: dart run tool/speech_eval/score.dart [options] <session.json> [...]',
  );
  sink.writeln();
  sink.writeln('Options:');
  sink.writeln(
    '  --suite <path>               Suite JSON (default: suites/es_pr_gate3.json)',
  );
  sink.writeln(
    '  --format markdown|json|both  Output format (default: markdown)',
  );
  sink.writeln(
    '  --out-md <path>              Write Markdown scorecard to file',
  );
  sink.writeln('  --out-json <path>            Write JSON scorecard to file');
  sink.writeln(
    '  --max-false-accept <double>  Max false accept rate in 0..1 (default: 0.05)',
  );
  sink.writeln(
    '  --min-true-accept <double>   Min true accept rate in 0..1 (default: 0.85)',
  );
  sink.writeln(
    '  --min-confidence <double>    Min confidence gate in 0..1 (default: suite)',
  );
  sink.writeln(
    '  --required-platforms <csv>   Required platforms or "none" (default: android,ios)',
  );
  sink.writeln(
    '  --allow-partial-coverage     Allow partial suite coverage when issuing a GO verdict',
  );
  sink.writeln(
    '  --print-checklist            Print live device capture checklist and exit 0',
  );
  sink.writeln('  --exit-on-fail               Exit 1 when verdict is NO-GO');
  sink.writeln('  -h, --help                   Show this help message');
}
