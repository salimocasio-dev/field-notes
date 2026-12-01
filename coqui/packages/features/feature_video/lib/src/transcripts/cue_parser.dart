/// Reads `.srt` and `.vtt` subtitle text into timed cues. Pure Dart: no Flutter.
library;

/// One subtitle line: shown from [start] to [end].
class Cue {
  const Cue({required this.start, required this.end, required this.text});

  final Duration start;
  final Duration end;

  /// The words, tags removed. A cue of several lines is joined with single
  /// spaces, so it is always one line of text.
  final String text;

  @override
  String toString() => 'Cue($start -> $end, $text)';
}

final _blockBreak = RegExp(r'\n[ \t]*\n');
final _stamp = r'(?:\d+:)?\d{1,2}:\d{2}[.,]\d{1,3}';
final _timing = RegExp('^\\s*($_stamp)\\s*-->\\s*($_stamp)');
final _tag = RegExp('<[^>]*>');
final _assTag = RegExp(r'\{\\[^}]*\}');
final _spaces = RegExp(r'\s+');

/// Parses WebVTT or SRT text into cues, sorted by start time.
///
/// Both formats mark a cue with a `start --> end` line, so one reader serves
/// both: the `WEBVTT` header, `NOTE`, `STYLE` and `REGION` blocks and cue
/// identifiers are skipped, and a bad block is skipped without stopping the
/// rest. Never throws: text that holds no cue gives an empty list.
///
/// Handles a UTF-8 BOM, CRLF and CR line ends, `,` or `.` before the
/// milliseconds, an optional hours part (`mm:ss.mmm`), cue settings after the
/// end time (`align:start position:10%`), markup (`<i>`, `<c.x>`,
/// `<00:00:01.000>`, `<v Name>`, `{\an8}`) and the entities `&amp;` `&lt;`
/// `&gt;` `&nbsp;`. Cues with no text are dropped.
List<Cue> parseSubtitles(String raw) {
  try {
    final text = raw
        .replaceFirst('﻿', '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final cues = <Cue>[];
    for (final block in text.split(_blockBreak)) {
      final cue = _parseBlock(block);
      if (cue != null) cues.add(cue);
    }
    final order = {for (var i = 0; i < cues.length; i++) cues[i]: i};
    cues.sort((a, b) {
      final c = a.start.compareTo(b.start);
      return c != 0 ? c : order[a]!.compareTo(order[b]!);
    });
    return cues;
  } on Object {
    return const [];
  }
}

Cue? _parseBlock(String block) {
  final lines = block.split('\n');
  final first = lines.firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
  final head = first.trimLeft();
  if (head.startsWith('NOTE') ||
      head.startsWith('STYLE') ||
      head.startsWith('REGION')) {
    return null;
  }
  final at = lines.indexWhereTiming();
  return at < 0 ? null : _cueAt(lines, at);
}

extension on List<String> {
  int indexWhereTiming() => indexWhere((l) => _timing.hasMatch(l));
}

Cue? _cueAt(List<String> lines, int at) {
  final m = _timing.firstMatch(lines[at])!;
  final start = _duration(m[1]!);
  final end = _duration(m[2]!);
  if (start == null || end == null) return null;
  final text = lines
      .skip(at + 1)
      .join(' ')
      .replaceAll(_tag, '')
      .replaceAll(_assTag, '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&amp;', '&')
      .replaceAll(' ', ' ')
      .replaceAll(_spaces, ' ')
      .trim();
  if (text.isEmpty) return null;
  return Cue(start: start, end: end < start ? start : end, text: text);
}

Duration? _duration(String s) {
  final parts = s.split(':');
  final last = parts.last.split(RegExp('[.,]'));
  final seconds = int.tryParse(last[0]);
  final millis = int.tryParse(last[1].padRight(3, '0'));
  final minutes = int.tryParse(parts[parts.length - 2]);
  final hours = parts.length == 3 ? int.tryParse(parts[0]) : 0;
  if (seconds == null || millis == null || minutes == null || hours == null) {
    return null;
  }
  final ms = ((hours * 60 + minutes) * 60 + seconds) * 1000 + millis;
  return Duration(milliseconds: ms); // non-motion
}
