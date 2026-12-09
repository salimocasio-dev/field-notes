import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/generic_3d_room_spec.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d_registry.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repo_root.dart';
import 'town_shots_support.dart';

/// Legacy hand-written 3D room scenes in `feature_town`.
///
/// This map may only shrink as rooms migrate to [Town3dSpecRoomScene]; it may
/// never grow or accept new room IDs.
const Map<String, String> _legacyHandWrittenRooms = {
  'family_house_kitchen': 'TownKitchen3dScene',
  'family_house_living': 'TownLiving3dScene',
  'family_house_bathroom': 'TownBathroom3dScene',
  'family_house_patio': 'TownPatio3dScene',
  'family_house_bedroom': 'TownBedroom3dScene',
};

/// Immutable ceiling of the original five legacy family-house room IDs so no
/// other room can ever be swapped into [_legacyHandWrittenRooms].
const Set<String> _originalLegacyRoomIds = {
  'family_house_kitchen',
  'family_house_living',
  'family_house_bathroom',
  'family_house_patio',
  'family_house_bedroom',
};

bool _isIdentChar(int codeUnit) =>
    (codeUnit >= 0x41 && codeUnit <= 0x5A) ||
    (codeUnit >= 0x61 && codeUnit <= 0x7A) ||
    (codeUnit >= 0x30 && codeUnit <= 0x39) ||
    codeUnit == 0x5F ||
    codeUnit == 0x24;

/// Strips Dart line (`//`) and block (`/* ... */`, including nested) comments
/// while preserving string literals (single, double, triple-quoted, and raw).
String _stripDartComments(String source) {
  final out = StringBuffer();
  final n = source.length;

  int scanRawString(int i, String delimiter) {
    out.write('r');
    out.write(delimiter);
    i += 1 + delimiter.length;
    while (i < n) {
      if (source.startsWith(delimiter, i)) {
        out.write(delimiter);
        return i + delimiter.length;
      }
      out.write(source[i]);
      i++;
    }
    return i;
  }

  late int Function(int i, int stopAtBraceDepth) scanCode;

  int scanString(int i, String delimiter) {
    out.write(delimiter);
    i += delimiter.length;
    while (i < n) {
      if (source[i] == r'\') {
        out.write(r'\');
        i++;
        if (i < n) {
          out.write(source[i]);
          i++;
        }
        continue;
      }
      if (source.startsWith(r'${', i)) {
        out.write(r'${');
        i = scanCode(i + 2, 1);
        continue;
      }
      if (source.startsWith(delimiter, i)) {
        out.write(delimiter);
        return i + delimiter.length;
      }
      out.write(source[i]);
      i++;
    }
    return i;
  }

  scanCode = (int i, int braceDepth) {
    while (i < n) {
      final ch = source[i];

      if (braceDepth > 0) {
        if (ch == '{') {
          out.write(ch);
          braceDepth++;
          i++;
          continue;
        }
        if (ch == '}') {
          out.write(ch);
          braceDepth--;
          i++;
          if (braceDepth == 0) return i;
          continue;
        }
      }

      if (source.startsWith('//', i)) {
        i += 2;
        while (i < n && source[i] != '\n') {
          i++;
        }
        if (i < n && source[i] == '\n') {
          out.write('\n');
          i++;
        }
        continue;
      }

      if (source.startsWith('/*', i)) {
        var commentDepth = 1;
        i += 2;
        while (i < n && commentDepth > 0) {
          if (source.startsWith('/*', i)) {
            commentDepth++;
            i += 2;
          } else if (source.startsWith('*/', i)) {
            commentDepth--;
            i += 2;
          } else {
            if (source[i] == '\n') {
              out.write('\n');
            }
            i++;
          }
        }
        continue;
      }

      if (ch == 'r' && (i == 0 || !_isIdentChar(source.codeUnitAt(i - 1)))) {
        if (source.startsWith("r'''", i)) {
          i = scanRawString(i, "'''");
          continue;
        }
        if (source.startsWith('r"""', i)) {
          i = scanRawString(i, '"""');
          continue;
        }
        if (source.startsWith("r'", i)) {
          i = scanRawString(i, "'");
          continue;
        }
        if (source.startsWith('r"', i)) {
          i = scanRawString(i, '"');
          continue;
        }
      }

      if (source.startsWith("'''", i)) {
        i = scanString(i, "'''");
        continue;
      }
      if (source.startsWith('"""', i)) {
        i = scanString(i, '"""');
        continue;
      }
      if (ch == "'") {
        i = scanString(i, "'");
        continue;
      }
      if (ch == '"') {
        i = scanString(i, '"');
        continue;
      }

      out.write(ch);
      i++;
    }
    return i;
  };

  scanCode(0, 0);
  return out.toString();
}

void main() {
  test(
    'legacy hand-written room allowlist can only shrink from the original five',
    () {
      expect(_legacyHandWrittenRooms.length, lessThanOrEqualTo(5));
      expect(
        _legacyHandWrittenRooms.keys.toSet().difference(_originalLegacyRoomIds),
        isEmpty,
      );
      expect(
        _legacyHandWrittenRooms.values.toSet().length,
        _legacyHandWrittenRooms.length,
      );
    },
  );

  test('createTown3dRoomScene builds every room from Town3dSpecRoomScene except the legacy five', () {
    final root = repoRoot();
    final townDir = Directory('${root.path}/content/town');
    final langDirs =
        townDir
            .listSync()
            .whereType<Directory>()
            .where((d) => Directory('${d.path}/rooms').existsSync())
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));

    final loadedContent = <String, TownShotContent>{};
    for (final dir in langDirs) {
      final lang = dir.uri.pathSegments.where((s) => s.isNotEmpty).last;
      loadedContent[lang] = TownShotContent.load(lang);
    }

    expect(loadedContent.containsKey('es'), isTrue);
    expect(loadedContent['es']!.rooms.length, greaterThanOrEqualTo(25));

    final registryFile = File(
      '${root.path}/coqui/packages/features/feature_town/lib/src/rooms/town_room_3d_registry.dart',
    );
    final registrySource = _stripDartComments(registryFile.readAsStringSync());
    final caseRegex = RegExp(r'''case\s+(?:'([^']*)'|"([^"]*)")\s*:''');
    final registryCaseIds = {
      for (final m in caseRegex.allMatches(registrySource))
        (m.group(1) ?? m.group(2))!,
    };
    expect(registryCaseIds, isNotEmpty);

    final seenLegacyRooms = <String>{};

    void checkRoom(
      String roomId, {
      TownRoomLayout? layout,
      Map<String, TownItem>? itemsById,
      required String source,
    }) {
      final scene = createTown3dRoomScene(
        roomId,
        layout: layout,
        itemsById: itemsById,
      );
      if (scene == null) return;

      final legacyClass = _legacyHandWrittenRooms[roomId];
      if (legacyClass != null) {
        seenLegacyRooms.add(roomId);
        expect(
          scene,
          isNot(isA<Town3dSpecRoomScene>()),
          reason:
              '$roomId ($source) now uses Town3dSpecRoomScene; remove it from '
              '_legacyHandWrittenRooms so the legacy list shrinks.',
        );
        expect(
          scene.runtimeType.toString(),
          legacyClass,
          reason:
              '$roomId ($source) must only use its legacy class '
              '$legacyClass or migrate to Town3dSpecRoomScene.',
        );
      } else {
        expect(
          scene,
          isA<Town3dSpecRoomScene>(),
          reason:
              'Room "$roomId" ($source) must use Town3dSpecRoomScene, '
              'got ${scene.runtimeType}.',
        );
      }
    }

    for (final entry in loadedContent.entries) {
      final lang = entry.key;
      final content = entry.value;
      for (final roomEntry in content.rooms.entries) {
        checkRoom(
          roomEntry.key,
          layout: roomEntry.value,
          itemsById: content.pack.items,
          source: 'content/$lang',
        );
      }
    }

    for (final roomId in generic3dTownRoomIds) {
      checkRoom(roomId, source: 'generic3dTownRoomIds');
    }

    for (final roomId in registryCaseIds) {
      checkRoom(roomId, source: 'registry switch');
    }

    for (final roomId in _legacyHandWrittenRooms.keys) {
      checkRoom(roomId, source: 'legacy allowlist');
    }

    expect(
      seenLegacyRooms,
      equals(_legacyHandWrittenRooms.keys.toSet()),
      reason:
          'Every legacy allowlist entry must still resolve to its legacy '
          'scene; remove any retired entry.',
    );
    expect(createTown3dRoomScene('unknown_room_id'), isNull);
  });

  test('no new hand-written Town3dRoomScene subclass exists in feature_town/lib', () {
    final libDir = Directory(
      '${repoRoot().path}/coqui/packages/features/feature_town/lib',
    );
    final dartFiles =
        libDir
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));

    final declRegex = RegExp(r'(?:class|mixin)\s+([A-Za-z_]\w*)([^{;]*)\{');
    final clauseRegex = RegExp(r'\b(?:extends|implements|on)\b([\s\S]*)');
    final targetNames = <String>{
      'Town3dRoomScene',
      'Town3dSpecRoomScene',
      ..._legacyHandWrittenRooms.values,
    }.map(RegExp.escape).join('|');
    final targetWordRegex = RegExp('\\b(?:$targetNames)\\b');

    final foundSubtypes = <String>{};
    for (final file in dartFiles) {
      final source = _stripDartComments(file.readAsStringSync());
      for (final match in declRegex.allMatches(source)) {
        final typeName = match.group(1)!;
        final header = match.group(2)!;
        final clauseMatch = clauseRegex.firstMatch(header);
        if (clauseMatch == null) continue;
        final clause = clauseMatch.group(1)!;
        if (targetWordRegex.hasMatch(clause)) {
          foundSubtypes.add(typeName);
        }
      }
    }

    expect(
      foundSubtypes,
      equals({'Town3dSpecRoomScene', ..._legacyHandWrittenRooms.values}),
      reason:
          'No new hand-written Town3dRoomScene subclass may be added in '
          'feature_town/lib; use Town3dRoomSpec + Town3dSpecRoomScene instead. '
          'If a legacy class was migrated and deleted, remove it from '
          '_legacyHandWrittenRooms.',
    );
  });
}
