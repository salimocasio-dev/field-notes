import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

class _LegacyCatalog implements CourseCatalog {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WordPictureCatalog extends _LegacyCatalog implements WordPictureCatalog {
  _WordPictureCatalog(this.wordPictureIndex);

  @override
  final WordPictureIndex wordPictureIndex;
}

const _sampleJson = '''
{
  "v": 1,
  "palabras": [
    {
      "w": "casa",
      "lugar": "casa",
      "picturable": true,
      "img": "word_assets/casa.png"
    },
    {
      "w": "saludar",
      "lugar": "casa",
      "picturable": true,
      "img": null,
      "espera": "pose"
    },
    {
      "w": "qué",
      "lugar": "casa",
      "picturable": false,
      "img": null
    },
    {
      "w": "bebé",
      "lugar": "casa",
      "picturable": true,
      "img": "word_assets/bebe-accented.png"
    },
    {
      "w": "bebe",
      "lugar": "cafe",
      "picturable": true,
      "img": null,
      "espera": "pose"
    }
  ]
}
''';

void main() {
  test('wordPictureIndexPath points to libros/word_assets/index.json', () {
    expect(wordPictureIndexPath, 'libros/word_assets/index.json');
  });

  group('WordPictureIndex.fromJson', () {
    test('parses drawn, pose-waiting, unpicturable, and accented entries', () {
      final index = WordPictureIndex.fromJson(
        jsonDecode(_sampleJson) as Map<String, dynamic>,
      );

      expect(index.isEmpty, isFalse);
      expect(index.isNotEmpty, isTrue);
      expect(index.length, 5);
      expect(index.entries.map((e) => e.word).toList(), [
        'casa',
        'saludar',
        'qué',
        'bebé',
        'bebe',
      ]);

      final casa = index.entryFor('casa')!;
      expect(casa.place, 'casa');
      expect(casa.picturable, isTrue);
      expect(casa.image, 'word_assets/casa.png');
      expect(casa.espera, isNull);
      expect(casa.hasPicture, isTrue);
      expect(casa.picturePath, 'word_assets/casa.png');
      expect(casa.isWaitingForPose, isFalse);

      final saludar = index.entryFor('saludar')!;
      expect(saludar.place, 'casa');
      expect(saludar.picturable, isTrue);
      expect(saludar.image, isNull);
      expect(saludar.espera, WordPictureEntry.waitingPose);
      expect(saludar.isWaitingForPose, isTrue);
      expect(saludar.hasPicture, isFalse);
      expect(saludar.picturePath, isNull);

      final que = index.entryFor('qué')!;
      expect(que.picturable, isFalse);
      expect(que.image, isNull);
      expect(que.espera, isNull);
      expect(que.isWaitingForPose, isFalse);
      expect(que.hasPicture, isFalse);
      expect(que.picturePath, isNull);

      final bebeAccented = index.entryFor('bebé')!;
      final bebeUnaccented = index.entryFor('bebe')!;
      expect(bebeAccented.hasPicture, isTrue);
      expect(bebeAccented.picturePath, 'word_assets/bebe-accented.png');
      expect(bebeAccented.isWaitingForPose, isFalse);
      expect(bebeUnaccented.place, 'cafe');
      expect(bebeUnaccented.isWaitingForPose, isTrue);
      expect(bebeUnaccented.hasPicture, isFalse);

      expect(index.entryFor('no-existe'), isNull);
    });

    test('entries and byWord are unmodifiable', () {
      final index = WordPictureIndex.fromJson(
        jsonDecode(_sampleJson) as Map<String, dynamic>,
      );
      expect(
        () => index.entries.add(index.entries.first),
        throwsUnsupportedError,
      );
      expect(
        () => index.byWord['nuevo'] = index.entries.first,
        throwsUnsupportedError,
      );
    });
  });

  group('WordPictureEntry path validation & safety', () {
    test('accepts valid paths and trims surrounding whitespace', () {
      expect(WordPictureEntry.isValidAssetPath('word_assets/casa.png'), isTrue);
      expect(
        WordPictureEntry.isValidAssetPath(' word_assets/casa.png '),
        isTrue,
      );
      expect(
        WordPictureEntry.isValidAssetPath('word_assets/bebe_1-a.png'),
        isTrue,
      );

      const padded = WordPictureEntry(
        word: 'casa',
        place: 'casa',
        picturable: true,
        image: ' word_assets/casa.png ',
      );
      expect(padded.hasPicture, isTrue);
      expect(padded.picturePath, 'word_assets/casa.png');

      const underscored = WordPictureEntry(
        word: 'bebé',
        place: 'casa',
        picturable: true,
        image: 'word_assets/bebe_1-a.png',
      );
      expect(underscored.hasPicture, isTrue);
      expect(underscored.picturePath, 'word_assets/bebe_1-a.png');
    });

    test('rejects picturable: false even with a valid word_assets path', () {
      const entry = WordPictureEntry(
        word: 'qué',
        place: 'casa',
        picturable: false,
        image: 'word_assets/que.png',
      );
      expect(entry.hasPicture, isFalse);
      expect(entry.picturePath, isNull);
    });

    test('rejects unsafe or malformed relative paths', () {
      const invalidPaths = [
        '',
        '   ',
        'word_assets/',
        '/word_assets/casa.png',
        'img/story-1.png',
        'libros/word_assets/casa.png',
        'word_assets/../img/x.png',
        'word_assets/%2e%2e/img/x.png',
        r'word_assets\casa.png',
        'word_assets/dir/',
        'word_assets//casa.png',
        'word_assets/.',
        'word_assets/./casa.png',
        'word_assets/casa.png?v=1',
        'word_assets/casa.png#frag',
        'word_assets/sub/casa.png',
        'word_assets/casa.jpg',
        'word_assets/Casa.png',
        'word_assets/.png',
      ];
      for (final path in invalidPaths) {
        expect(
          WordPictureEntry.isValidAssetPath(path),
          isFalse,
          reason: 'Expected invalid path: "$path"',
        );
        final entry = WordPictureEntry(
          word: 'casa',
          place: 'casa',
          picturable: true,
          image: path,
        );
        expect(entry.hasPicture, isFalse, reason: 'Path: "$path"');
        expect(entry.picturePath, isNull, reason: 'Path: "$path"');

        final parsed = WordPictureEntry.fromJson({
          'w': 'casa',
          'lugar': 'casa',
          'picturable': true,
          'img': path,
        });
        expect(parsed.image, path, reason: 'Path: "$path"');
        expect(parsed.hasPicture, isFalse, reason: 'Path: "$path"');
        expect(parsed.picturePath, isNull, reason: 'Path: "$path"');
      }
    });
  });

  group('toJson round-trip', () {
    test('round-trips index and matches draw.js key rules', () {
      final index = WordPictureIndex.fromJson(
        jsonDecode(_sampleJson) as Map<String, dynamic>,
      );
      final encoded = index.toJson();
      expect(WordPictureIndex.fromJson(encoded), index);

      final rawList = encoded['palabras'] as List<Map<String, dynamic>>;
      expect(rawList[0].containsKey('espera'), isFalse);
      expect(rawList[0]['img'], 'word_assets/casa.png');

      expect(rawList[1].containsKey('img'), isTrue);
      expect(rawList[1]['img'], isNull);
      expect(rawList[1]['espera'], 'pose');

      expect(rawList[2].containsKey('img'), isTrue);
      expect(rawList[2]['img'], isNull);
      expect(rawList[2].containsKey('espera'), isFalse);
    });
  });

  group('equality and hashCode', () {
    test('compares all fields and keeps pose-waiting distinct', () {
      const a1 = WordPictureEntry(
        word: 'casa',
        place: 'casa',
        picturable: true,
        image: 'word_assets/casa.png',
      );
      const a2 = WordPictureEntry(
        word: 'casa',
        place: 'casa',
        picturable: true,
        image: 'word_assets/casa.png',
      );
      const pose = WordPictureEntry(
        word: 'saludar',
        place: 'casa',
        picturable: true,
        espera: 'pose',
      );
      const unpicturable = WordPictureEntry(
        word: 'saludar',
        place: 'casa',
        picturable: false,
      );
      const poseCleared = WordPictureEntry(
        word: 'saludar',
        place: 'casa',
        picturable: true,
      );

      expect(a1, a2);
      expect(a1.hashCode, a2.hashCode);
      expect(pose, isNot(unpicturable));
      expect(pose, isNot(poseCleared));

      final idx1 = WordPictureIndex(entries: const [a1, pose]);
      final idx2 = WordPictureIndex(entries: const [a2, pose]);
      final idxDiffOrder = WordPictureIndex(entries: const [pose, a1]);
      expect(idx1, idx2);
      expect(idx1.hashCode, idx2.hashCode);
      expect(idx1, isNot(idxDiffOrder));
    });
  });

  group('malformed input validation', () {
    test(
      'rejects invalid version or palabras in WordPictureIndex.fromJson',
      () {
        for (final badVersion in [2, '1', null, true]) {
          expect(
            () => WordPictureIndex.fromJson({'v': badVersion, 'palabras': []}),
            throwsFormatException,
            reason: 'Version: $badVersion',
          );
        }
        expect(
          () => WordPictureIndex.fromJson({'palabras': []}),
          throwsFormatException,
        );
        expect(
          () => WordPictureIndex.fromJson({'v': 1}),
          throwsFormatException,
        );
        expect(
          () => WordPictureIndex.fromJson({'v': 1, 'palabras': 'not-a-list'}),
          throwsFormatException,
        );
        expect(
          () => WordPictureIndex.fromJson({
            'v': 1,
            'palabras': ['not-a-map'],
          }),
          throwsFormatException,
        );
      },
    );

    test('rejects invalid WordPictureEntry fields in fromJson', () {
      Map<String, dynamic> validEntry() => {
        'w': 'casa',
        'lugar': 'casa',
        'picturable': true,
        'img': 'word_assets/casa.png',
      };

      final badEntries = <Map<String, dynamic>>[
        validEntry()..remove('w'),
        validEntry()..['w'] = '',
        validEntry()..['w'] = '   ',
        validEntry()..['w'] = 42,
        validEntry()..remove('lugar'),
        validEntry()..['lugar'] = '',
        validEntry()..['lugar'] = '  ',
        validEntry()..['lugar'] = 123,
        validEntry()..remove('picturable'),
        validEntry()..['picturable'] = 'true',
        validEntry()..['picturable'] = 1,
        validEntry()..['img'] = 123,
        validEntry()..['img'] = true,
        validEntry()..['espera'] = '',
        validEntry()..['espera'] = '   ',
        validEntry()..['espera'] = 7,
      ];

      for (final entry in badEntries) {
        expect(
          () => WordPictureIndex.fromJson({
            'v': 1,
            'palabras': [entry],
          }),
          throwsFormatException,
          reason: 'Entry: $entry',
        );
      }
    });

    test('rejects duplicate words in fromJson and constructor', () {
      const e1 = WordPictureEntry(
        word: 'casa',
        place: 'casa',
        picturable: true,
        image: 'word_assets/casa.png',
      );
      const e2 = WordPictureEntry(
        word: 'casa',
        place: 'cocina',
        picturable: false,
      );

      expect(
        () => WordPictureIndex.fromJson({
          'v': 1,
          'palabras': [e1.toJson(), e2.toJson()],
        }),
        throwsFormatException,
      );
      expect(
        () => WordPictureIndex(entries: const [e1, e2]),
        throwsArgumentError,
      );
    });
  });

  group('CourseWordPictures extension', () {
    test('legacy CourseCatalog defaults to empty index and null lookups', () {
      final CourseCatalog course = _LegacyCatalog();
      expect(course.wordPictureIndex.isEmpty, isTrue);
      expect(course.wordPictures, isEmpty);
      expect(course.wordPicture('casa'), isNull);
      expect(course.wordPicturePath('casa'), isNull);
    });

    test('CourseCatalog implementing WordPictureCatalog delegates', () {
      final index = WordPictureIndex.fromJson(
        jsonDecode(_sampleJson) as Map<String, dynamic>,
      );
      final CourseCatalog course = _WordPictureCatalog(index);

      expect(course.wordPictureIndex, index);
      expect(course.wordPictures.length, 5);
      expect(course.wordPicture('casa')?.picturePath, 'word_assets/casa.png');
      expect(course.wordPicturePath('casa'), 'word_assets/casa.png');

      final pose = course.wordPicture('saludar');
      expect(pose, isNotNull);
      expect(pose!.picturable, isTrue);
      expect(pose.isWaitingForPose, isTrue);
      expect(course.wordPicturePath('saludar'), isNull);

      expect(course.wordPicture('qué')?.picturable, isFalse);
      expect(course.wordPicturePath('qué'), isNull);

      expect(course.wordPicturePath('bebé'), 'word_assets/bebe-accented.png');
      expect(course.wordPicturePath('bebe'), isNull);

      expect(course.wordPicture('no-existe'), isNull);
      expect(course.wordPicturePath('no-existe'), isNull);
    });
  });
}
