import 'package:feature_video/src/transcripts/cue_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('SRT: numbered cues with comma milliseconds', () {
    final cues = parseSubtitles(
      '1\n00:00:01,000 --> 00:00:03,500\nHola, amigos.\n\n'
      '2\n00:00:04,000 --> 00:00:06,000\nBienvenidos.\n',
    );
    expect(cues, hasLength(2));
    expect(cues[0].start, const Duration(seconds: 1));
    expect(cues[0].end, const Duration(seconds: 3, milliseconds: 500));
    expect(cues[0].text, 'Hola, amigos.');
    expect(cues[1].text, 'Bienvenidos.');
  });

  test('VTT: header, dot milliseconds', () {
    final cues = parseSubtitles(
      'WEBVTT\n\n00:00:01.250 --> 00:00:02.000\nUno\n\n'
      '01:02:03.004 --> 01:02:04.000\nDos\n',
    );
    expect(cues, hasLength(2));
    expect(cues[0].start, const Duration(seconds: 1, milliseconds: 250));
    expect(
      cues[1].start,
      const Duration(hours: 1, minutes: 2, seconds: 3, milliseconds: 4),
    );
  });

  test('VTT without hours: mm:ss.mmm', () {
    final cues = parseSubtitles('WEBVTT\n\n01:05.500 --> 01:07.000\nHola\n');
    expect(
      cues.single.start,
      const Duration(minutes: 1, seconds: 5, milliseconds: 500),
    );
    expect(cues.single.end, const Duration(minutes: 1, seconds: 7));
  });

  test('a multi-line cue is joined with one space', () {
    final cues = parseSubtitles(
      '1\n00:00:01,000 --> 00:00:02,000\nPrimera línea\nsegunda línea\n',
    );
    expect(cues.single.text, 'Primera línea segunda línea');
  });

  test('HTML and VTT tags are removed, entities decoded', () {
    final cues = parseSubtitles(
      'WEBVTT\n\n00:00:01.000 --> 00:00:03.000\n'
      '<v Ana><i>Hola</i> <c.yellow>mundo</c> <00:00:02.000>&amp; &lt;tú&gt;&nbsp;yo\n',
    );
    expect(cues.single.text, 'Hola mundo & <tú> yo');
  });

  test('ASS override tags in SRT are removed', () {
    final cues = parseSubtitles(
      '1\n00:00:01,000 --> 00:00:02,000\n{\\an8}Arriba\n',
    );
    expect(cues.single.text, 'Arriba');
  });

  test('a BOM at the start is ignored', () {
    final cues = parseSubtitles(
      '﻿WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nHola\n',
    );
    expect(cues.single.text, 'Hola');
    final srt = parseSubtitles('﻿1\n00:00:01,000 --> 00:00:02,000\nHola\n');
    expect(srt.single.text, 'Hola');
  });

  test('CRLF and CR line ends', () {
    final crlf = parseSubtitles(
      '1\r\n00:00:01,000 --> 00:00:02,000\r\nUno\r\ndos\r\n\r\n'
      '2\r\n00:00:03,000 --> 00:00:04,000\r\nTres\r\n',
    );
    expect(crlf.map((c) => c.text), ['Uno dos', 'Tres']);
    final cr = parseSubtitles(
      '1\r00:00:01,000 --> 00:00:02,000\rUno\r\r2\r00:00:03,000 --> 00:00:04,000\rDos',
    );
    expect(cr.map((c) => c.text), ['Uno', 'Dos']);
  });

  test('comma and dot milliseconds mean the same', () {
    final a = parseSubtitles('00:00:01,500 --> 00:00:02,000\nA\n');
    final b = parseSubtitles('00:00:01.500 --> 00:00:02.000\nA\n');
    expect(a.single.start, b.single.start);
  });

  test('short millisecond digits are a fraction, not a count', () {
    final c = parseSubtitles('00:00:01.5 --> 00:00:02.25\nA\n').single;
    expect(c.start, const Duration(seconds: 1, milliseconds: 500));
    expect(c.end, const Duration(seconds: 2, milliseconds: 250));
  });

  test('cue settings after the end time are ignored', () {
    final cues = parseSubtitles(
      'WEBVTT\n\n00:00:01.000 --> 00:00:02.000 align:start position:10% line:90%\nHola\n',
    );
    expect(cues.single.text, 'Hola');
    expect(cues.single.end, const Duration(seconds: 2));
  });

  test('NOTE, STYLE and REGION blocks and identifiers are skipped', () {
    final cues = parseSubtitles(
      'WEBVTT - a title\n\nNOTE this is a comment\n00:00:09.000 --> 00:00:10.000\nnot a cue\n\n'
      'STYLE\n::cue { color: red }\n\nREGION\nid:r1\n\n'
      'intro\n00:00:01.000 --> 00:00:02.000\nHola\n',
    );
    expect(cues.map((c) => c.text), ['Hola']);
  });

  test('a header glued to the first cue still gives the cue', () {
    final cues = parseSubtitles(
      'WEBVTT\n00:00:01.000 --> 00:00:02.000\nHola\n',
    );
    expect(cues.single.text, 'Hola');
  });

  test('empty cues are dropped, bad blocks skipped, the rest kept', () {
    final cues = parseSubtitles(
      '1\n00:00:01,000 --> 00:00:02,000\n\n\n'
      '2\n00:00:0x,000 --> 00:00:04,000\nbroken\n\n'
      '3\n00:00:05,000 --> 00:00:06,000\n<i> </i>\n\n'
      '4\n00:00:07,000 --> 00:00:08,000\nBien\n',
    );
    expect(cues.map((c) => c.text), ['Bien']);
  });

  test('cues come back sorted by start, ties in file order', () {
    final cues = parseSubtitles(
      '00:00:05.000 --> 00:00:06.000\nC\n\n'
      '00:00:01.000 --> 00:00:02.000\nA\n\n'
      '00:00:01.000 --> 00:00:03.000\nB\n',
    );
    expect(cues.map((c) => c.text), ['A', 'B', 'C']);
  });

  test('an end before the start is lifted to the start', () {
    final c = parseSubtitles('00:00:05.000 --> 00:00:04.000\nA\n').single;
    expect(c.end, c.start);
  });

  test('garbage and empty input give no cues and never throw', () {
    for (final raw in [
      '',
      '   \n\n  ',
      'just some words',
      '-->',
      '00:00 --> 00:01',
      '\u0000\u0001￿',
      'WEBVTT',
      '1\n00:00:01,000 -->',
      '99999999999999999999:00:01,000 --> 00:00:02,000\nA',
    ]) {
      expect(() => parseSubtitles(raw), returnsNormally, reason: raw);
    }
    expect(parseSubtitles('just some words'), isEmpty);
    expect(parseSubtitles(''), isEmpty);
    expect(parseSubtitles('WEBVTT'), isEmpty);
  });
}
