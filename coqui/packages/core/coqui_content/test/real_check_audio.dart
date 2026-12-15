import 'dart:convert';
import 'dart:io';

import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

bool scriptsAreRecorded(Directory checkDirectory, String scriptsName) {
  final scripts = File('${checkDirectory.path}/$scriptsName');
  final json = jsonDecode(scripts.readAsStringSync()) as Map<String, dynamic>;
  expect(json['recorded'], isA<bool>(), reason: '${scripts.path}: recorded');
  return json['recorded'] as bool;
}

void expectCheckClipAudio(
  CheckAudioClip clip,
  ClipInfo? clipInfo, {
  required bool recorded,
  required Directory checkDirectory,
}) {
  final id = clip.clipId;
  expect(clip.isRecorded, recorded, reason: id);
  if (!recorded) {
    expect(clip.audioPath, isNull, reason: id);
    expect(clipInfo, isNull, reason: id);
    return;
  }

  expect(clip.endMs, greaterThan(clip.startMs), reason: id);
  expect(clipInfo, isNotNull, reason: id);
  final path = clip.audioPath;
  expect(
    path,
    matches(r'^(?:[\w.-]+/)*[\w.-]+\.mp3$'),
    reason: '$id: expected a relative MP3 path',
  );
  expect(path!.split('/'), isNot(contains(anyOf('.', '..'))), reason: id);
  final file = File('${checkDirectory.path}/$path');
  expect(file.existsSync(), isTrue, reason: '$id: missing MP3 ${file.path}');
}
