import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

class _LegacyCatalog implements CourseCatalog {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TableCatalog extends _LegacyCatalog implements WordTableCatalog {
  @override
  Map<String, String> get wordTable => const {
    'bebe': 'bebe',
    'tu': 'tú',
    'vacio': '',
  };

  @override
  String resolveWord(String testedId, {Map<String, dynamic>? storyPalabras}) {
    final story = storyPalabras?[testedId];
    if (story is String && story.isNotEmpty) return story;
    final word = wordTable[testedId];
    if (word != null && word.isNotEmpty) return word;
    return testedId;
  }
}

void main() {
  group('legacy CourseCatalog without WordTableCatalog', () {
    final CourseCatalog course = _LegacyCatalog();

    test('wordTable is empty', () {
      expect(course.wordTable, isEmpty);
    });

    test('resolveWord uses only storyPalabras', () {
      expect(
        course.resolveWord('bebe', storyPalabras: {'bebe': 'bebé'}),
        'bebé',
      );
      expect(course.resolveWord('bebe', storyPalabras: {'bebe': ''}), 'bebe');
      expect(course.resolveWord('bebe', storyPalabras: {'bebe': 3}), 'bebe');
      expect(course.resolveWord('bebe', storyPalabras: {'otro': 'x'}), 'bebe');
      expect(course.resolveWord('bebe'), 'bebe');
      expect(course.resolveWord('-', storyPalabras: {'-': '-'}), '-');
    });
  });

  group('CourseCatalog implementing WordTableCatalog', () {
    final CourseCatalog course = _TableCatalog();

    test('wordTable is the catalog table', () {
      expect(course.wordTable, {'bebe': 'bebe', 'tu': 'tú', 'vacio': ''});
      expect(course.wordTable['tu'], 'tú');
    });

    test('resolveWord delegates and passes storyPalabras through', () {
      expect(
        course.resolveWord('bebe', storyPalabras: {'bebe': 'bebé'}),
        'bebé',
      );
      expect(course.resolveWord('tu'), 'tú');
      expect(course.resolveWord('tu', storyPalabras: {'tu': 'tu'}), 'tu');
      expect(course.resolveWord('vacio'), 'vacio');
      expect(course.resolveWord('nada'), 'nada');
    });
  });
}
