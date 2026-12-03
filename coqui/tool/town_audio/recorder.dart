// Recording: the request, the transport, the ledger and the encode.
//
// Pure Dart (dart: libraries only). The transport, the encoder, the sleep and
// the clock are handed in, so tests never touch the network or ffmpeg.
//
// The key is sent only as the `x-goog-api-key` header. It is never in the URL
// and every message that could echo the server is scrubbed of it.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'plan.dart';

/// What the transport gives back: a status and the body as text.
class HttpReply {
  const HttpReply(this.status, this.body);
  final int status;
  final String body;
}

/// One POST. Throws [TimeoutException] when [timeout] passes.
typedef Transport = Future<HttpReply> Function(
  Uri url,
  Map<String, String> headers,
  String body,
  Duration timeout,
);

/// The audio the model sent: raw 16-bit mono PCM at [rate], or a WAV file.
class AudioInput {
  const AudioInput.pcm(this.rate) : wav = false;
  const AudioInput.wav() : rate = 0, wav = true;
  final bool wav;
  final int rate;
}

/// Writes [audio] to [outPath] as mono 24 kHz 48 kbit/s mp3. Throws on failure.
typedef Encoder = Future<void> Function(
  Uint8List audio,
  AudioInput input,
  String outPath,
);

/// The real network call (60 seconds is the caller's timeout).
Future<HttpReply> httpTransport(
  Uri url,
  Map<String, String> headers,
  String body,
  Duration timeout,
) async {
  final client = HttpClient();
  try {
    return await (() async {
      final request = await client.postUrl(url);
      headers.forEach(request.headers.set);
      request.add(utf8.encode(body));
      final response = await request.close();
      final text = await utf8.decodeStream(response);
      return HttpReply(response.statusCode, text);
    })().timeout(timeout);
  } finally {
    client.close(force: true);
  }
}

/// Does `ffmpeg` run?
Future<bool> ffmpegRuns() async {
  try {
    return (await Process.run('ffmpeg', ['-version'])).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

/// ffmpeg, the same file as `historia/tools/voz.py` makes (mono, 24 kHz,
/// 48 kbit/s mp3), with no metadata so a retake is byte-stable.
Future<void> ffmpegEncode(
  Uint8List audio,
  AudioInput input,
  String outPath,
) async {
  final process = await Process.start('ffmpeg', [
    '-y',
    '-loglevel',
    'error',
    if (!input.wav) ...['-f', 's16le', '-ar', '${input.rate}', '-ac', '1'],
    '-i',
    'pipe:0',
    '-ac',
    '1',
    '-ar',
    '24000',
    '-c:a',
    'libmp3lame',
    '-b:a',
    '48k',
    '-map_metadata',
    '-1',
    '-fflags',
    '+bitexact',
    '-flags:a',
    '+bitexact',
    '-f',
    'mp3',
    outPath,
  ]);
  final stderrText = utf8.decodeStream(process.stderr);
  process.stdout.drain<void>();
  try {
    process.stdin.add(audio);
    await process.stdin.close();
  } on SocketException {
    // ffmpeg quit early; its exit code says why.
  }
  final code = await process.exitCode;
  if (code != 0) throw StateError('ffmpeg exited $code: ${await stderrText}');
}

/// The endpoint of page 31 section 2.1, Example 2.
Uri endpoint(String model) => Uri.parse(
  'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
);

/// The request body of page 31 section 2.1, Example 2: the text verbatim, the
/// style apart from it.
Map<String, Object?> requestBody(ClipSpec clip, String voiceName) => {
  'contents': [
    {
      'role': 'user',
      'parts': [
        {
          'text': clip.text,
          'speechMetadata': {'style': clip.style},
        },
      ],
    },
  ],
  'generationConfig': {
    'maxOutputTokens': maxOutputTokens,
    'responseModalities': ['AUDIO'],
    'speechConfig': {
      'voiceConfig': {
        'prebuiltVoiceConfig': {'voiceName': voiceName},
      },
    },
  },
};

/// The most one call can cost: its request body (UTF-8 bytes are never fewer
/// than tokens) at the input price, plus the output limit at the output price.
double worstCaseUsd(String body, Price price) =>
    utf8.encode(body).length * price.inputPerM / 1e6 +
    maxOutputTokens * price.outputPerM / 1e6;

// --- the ledger ---------------------------------------------------------------

class LedgerError implements Exception {
  LedgerError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// `<out>/audio/<dialect>/recordings.json`: what was spent, per clip.
class Ledger {
  Ledger._(this.file, this.clips);
  final File file;
  final Map<String, Map<String, Object?>> clips;

  /// A missing file is a new ledger; a file that does not parse is an error
  /// (never silently a zero).
  static Ledger load(File file) {
    if (!file.existsSync()) return Ledger._(file, {});
    try {
      final data = jsonDecode(file.readAsStringSync());
      if (data is! Map || data['totalUsd'] is! num || data['clips'] is! Map) {
        throw const FormatException('wrong shape');
      }
      final clips = <String, Map<String, Object?>>{};
      for (final e in (data['clips'] as Map).entries) {
        final c = e.value;
        if (c is! Map ||
            c['usd'] is! num ||
            c['finished'] is! bool ||
            c['voiceId'] is! String ||
            c['text'] is! String ||
            c['style'] is! String) {
          throw FormatException('bad entry ${e.key}');
        }
        clips['${e.key}'] = c.cast<String, Object?>();
      }
      return Ledger._(file, clips);
    } on FormatException catch (e) {
      throw LedgerError(
        'the ledger ${file.path} is corrupt (${e.message}); fix or restore it '
        'by hand, it is never reset',
      );
    }
  }

  double get totalUsd =>
      _round(clips.values.fold(0.0, (a, c) => a + (c['usd'] as num)));

  /// Done: finished with the same voice (logical and stored), text and style,
  /// and the mp3 is there.
  bool isDone(ClipSpec clip, String storedVoice, File mp3) {
    final c = clips[clip.id];
    return c != null &&
        c['finished'] == true &&
        c['voiceId'] == clip.voiceId &&
        c['storedVoice'] == storedVoice &&
        c['text'] == clip.text &&
        c['style'] == clip.style &&
        mp3.existsSync();
  }

  /// Adds one paid call. A clip's earlier spend stays.
  void add(
    ClipSpec clip,
    String storedVoice, {
    required double usd,
    required bool finished,
  }) {
    final before = (clips[clip.id]?['usd'] as num?) ?? 0;
    clips[clip.id] = {
      'voiceId': clip.voiceId,
      'storedVoice': storedVoice,
      'text': clip.text,
      'style': clip.style,
      'seconds': clip.seconds,
      'usd': _round(before + usd),
      'finished': finished,
    };
  }

  /// Marks a clip finished (its spend was added when the call came back).
  void finish(ClipSpec clip) => clips[clip.id]!['finished'] = true;

  /// Written atomically: a temp file, then a rename.
  void save() {
    final text = const JsonEncoder.withIndent('  ')
        .convert(_sorted({'totalUsd': totalUsd, 'clips': clips}));
    file.parent.createSync(recursive: true);
    final tmp = File('${file.path}.tmp')..writeAsStringSync('$text\n');
    tmp.renameSync(file.path);
  }
}

double _round(double v) => double.parse(v.toStringAsFixed(10));

Object? _sorted(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((k) => '$k').toList()..sort();
    return {for (final k in keys) k: _sorted(v[k])};
  }
  if (v is List) return [for (final e in v) _sorted(e)];
  return v;
}

// --- the answer ---------------------------------------------------------------

class _Audio {
  _Audio(this.bytes, this.input, {this.cut = false});
  final Uint8List bytes;

  /// The first candidate stopped at the token limit: the audio is cut.
  final bool cut;
  final AudioInput? input; // null: a mime type we do not know
}

/// The audio parts of a response, joined; null when there is none.
_Audio? _audioOf(Map<String, Object?> json) {
  final candidates = json['candidates'];
  if (candidates is! List || candidates.isEmpty) return null;
  final content = (candidates.first as Map?)?['content'];
  final parts = content is Map ? content['parts'] : null;
  if (parts is! List) return null;
  final bytes = BytesBuilder();
  String? mime;
  for (final p in parts) {
    final data = p is Map ? p['inlineData'] : null;
    if (data is! Map || data['data'] is! String) continue;
    final m = '${data['mimeType']}'.toLowerCase().replaceAll(' ', '');
    if (mime != null && mime != m) return _Audio(Uint8List(0), null);
    mime = m;
    bytes.add(base64Decode(data['data'] as String));
  }
  if (mime == null) return null;
  final cut = (candidates.first as Map)['finishReason'] == 'MAX_TOKENS';
  final kind = mime.split(';').first;
  AudioInput? input;
  if (kind == 'audio/l16' || kind == 'audio/pcm') {
    final rate = RegExp(r'rate=(\d+)').firstMatch(mime)?.group(1);
    input = AudioInput.pcm(rate == null ? 24000 : int.parse(rate));
  } else if (kind == 'audio/wav' ||
      kind == 'audio/x-wav' ||
      kind == 'audio/wave') {
    input = const AudioInput.wav();
  }
  return _Audio(bytes.takeBytes(), input, cut: cut);
}

// --- the run ------------------------------------------------------------------

/// Everything `record` needs besides the plan.
class RecordJob {
  RecordJob({
    required this.plan,
    required this.voices,
    required this.apiKey,
    required this.outDir,
    required this.out,
    required this.transport,
    required this.encoder,
    required this.sleep,
    required this.now,
  });
  final Plan plan;
  final Map<String, String> voices;
  final String apiKey;
  final String outDir;
  final StringSink out;
  final Transport transport;
  final Encoder encoder;
  final Future<void> Function(Duration) sleep;
  final DateTime now;
}

const _timeout = Duration(seconds: 60);
const _waits = [Duration(seconds: 5), Duration(seconds: 15)];

/// The ledger of [outDir] for [plan].
File ledgerFile(String outDir, Plan plan) =>
    File('$outDir/audio/${plan.dialect}/recordings.json');

/// Records the clips still to do, one at a time. Returns the exit code: 0 when
/// every clip is done, 1 when it stopped (the ledger is always up to date).
Future<int> record(RecordJob job) async {
  final plan = job.plan;
  final price = standardPriceOn(job.now);
  final buffer = plan.retakeBuffer;
  final ledger = Ledger.load(ledgerFile(job.outDir, plan));
  File mp3Of(ClipSpec c) => File('${job.outDir}/${c.path}');

  final todo = [
    for (final c in plan.clips)
      if (!ledger.isDone(c, job.voices[c.voiceId]!, mp3Of(c))) c,
  ];
  final need = todo.fold(0.0, (a, c) => a + c.usd(price)) * buffer;
  String usd(double v) => '\$${v.toStringAsFixed(4)}';
  if (ledger.totalUsd + need > approvedCapUsd) {
    job.out.writeln(
      'Refused: already spent ${usd(ledger.totalUsd)} + ${usd(need)} still to '
      'record (with the retake buffer) is over the ${usd(approvedCapUsd)} cap. '
      'No call was made.',
    );
    return 1;
  }
  job.out.writeln(
    '${todo.length} of ${plan.clips.length} clips to record, '
    '${plan.clips.length - todo.length} already done. '
    'Price: Standard ${job.now.toUtc().year >= 2027 ? 2027 : 2026}.',
  );

  String scrub(String s) {
    final cleaned = s.replaceAll(job.apiKey, '***');
    return cleaned.length > 300 ? '${cleaned.substring(0, 300)}...' : cleaned;
  }

  // Saves what was paid for, so nothing is lost, then stops.
  int stop(ClipSpec clip, String why, {List<int>? raw}) {
    if (raw != null) {
      final file = File('${mp3Of(clip).parent.path}/${clip.id}.raw');
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(raw);
      job.out.writeln('  raw answer saved: ${file.path}');
    }
    job.out.writeln('Stopped at ${clip.id}: ${scrub(why)}');
    return 1;
  }

  for (final clip in todo) {
    final stored = job.voices[clip.voiceId]!;
    final body = jsonEncode(requestBody(clip, stored));
    final worst = worstCaseUsd(body, price);
    final headers = {
      'content-type': 'application/json',
      'x-goog-api-key': job.apiKey,
    };

    HttpReply? reply;
    for (var attempt = 0; attempt < 3; attempt++) {
      // Before every call, retries included: could it pass the cap?
      if (ledger.totalUsd + worst > approvedCapUsd) {
        return stop(
          clip,
          'spent ${usd(ledger.totalUsd)} + ${usd(worst)} (the most one call '
          'can cost) would pass the ${usd(approvedCapUsd)} cap',
        );
      }
      try {
        reply = await job.transport(
          endpoint(plan.model),
          headers,
          body,
          _timeout,
        );
      } on Object catch (e) {
        // It may have been billed anyway: count the worst case, not finished.
        ledger.add(clip, stored, usd: worst, finished: false);
        ledger.save();
        final why = e is TimeoutException
            ? 'no answer in ${_timeout.inSeconds} seconds'
            : 'the call failed ($e)';
        return stop(clip, '$why; counted as spent in case it was billed');
      }
      final retry = reply.status == 429 || reply.status == 503;
      if (!retry || attempt == 2) break;
      job.out.writeln('  ${clip.id}: HTTP ${reply.status}, waiting to retry');
      await job.sleep(_waits[attempt]);
    }
    if (reply!.status != 200) {
      return stop(clip, 'HTTP ${reply.status}: ${reply.body}');
    }

    // From here the call is paid: count it and save before anything else.
    Map<String, Object?>? json;
    try {
      final decoded = jsonDecode(reply.body);
      if (decoded is Map<String, Object?>) json = decoded;
    } on FormatException {
      // handled below
    }
    final usage = json?['usageMetadata'];
    final paid =
        usage is Map &&
            usage['promptTokenCount'] is num &&
            usage['candidatesTokenCount'] is num
        ? (usage['promptTokenCount'] as num) * price.inputPerM / 1e6 +
              ((usage['candidatesTokenCount'] as num) +
                      (usage['thoughtsTokenCount'] is num
                          ? usage['thoughtsTokenCount'] as num
                          : 0)) *
                  price.outputPerM /
                  1e6
        : worst; // no usable usage: count the worst case
    ledger.add(clip, stored, usd: paid, finished: false);
    ledger.save();

    _Audio? audio;
    try {
      audio = json == null ? null : _audioOf(json);
    } on Object {
      audio = null; // bad base64, an odd shape: the no-audio path
    }
    if (paid > worst) {
      return stop(
        clip,
        'billed ${usd(paid)}, above the ${usd(worst)} limit of one call: the '
        'output limit was not honoured (spend saved in the ledger)',
        raw: audio?.bytes ?? utf8.encode(reply.body),
      );
    }
    if (audio != null && audio.cut) {
      return stop(
        clip,
        'the audio was cut at the $maxOutputTokens token limit '
        '(MAX_TOKENS); the spend is saved, the clip is not finished',
        raw: audio.bytes,
      );
    }
    if (audio == null) {
      return stop(
        clip,
        'the answer had no usable audio',
        raw: utf8.encode(reply.body),
      );
    }
    final input = audio.input;
    if (input == null) {
      return stop(
        clip,
        'the answer has an audio type this tool does not know',
        raw: audio.bytes,
      );
    }
    final target = mp3Of(clip);
    final tmp = File('${target.path}.part');
    try {
      target.parent.createSync(recursive: true);
      await job.encoder(audio.bytes, input, tmp.path);
      tmp.renameSync(target.path);
    } on Object catch (e) {
      if (tmp.existsSync()) tmp.deleteSync();
      return stop(clip, 'encoding failed ($e)', raw: audio.bytes);
    }
    ledger.finish(clip);
    ledger.save();
    job.out.writeln(
      '  recorded ${clip.id}  ${usd(paid)}  (spent ${usd(ledger.totalUsd)})',
    );
  }
  job.out.writeln('Done. Spent in total: ${usd(ledger.totalUsd)}.');
  return 0;
}
