import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_word_meaning.dart';
import 'package:flutter_test/flutter_test.dart';

/// Counts rebuilds. Anything else the controller should not touch here throws.
class _Host implements RoomScreenHost {
  int rebuilds = 0;

  @override
  void update(void Function() change) {
    rebuilds++;
    change();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('the same meaning twice hides it, another one replaces it', () {
    final host = _Host();
    final words = RoomWordMeaning(host, RoomSession());
    addTearDown(words.selectedWordMeaningNotifier.dispose);

    expect(words.toggleSelectedWordMeaning('a'), 'a');
    expect(words.toggleSelectedWordMeaning('b'), 'b');
    expect(words.selectedWordMeaning, 'b');
    expect(words.selectedWordMeaningNotifier.value, 'b');
    expect(words.toggleSelectedWordMeaning('b'), isNull);
    expect(words.selectedWordMeaning, isNull);
    expect(words.selectedWordMeaningNotifier.value, isNull);
    expect(host.rebuilds, 3);
  });

  test('clearing drops the meaning and older lookups without a rebuild', () {
    final host = _Host();
    final words = RoomWordMeaning(host, RoomSession());
    addTearDown(words.selectedWordMeaningNotifier.dispose);
    words.toggleSelectedWordMeaning('a');
    final before = words.wordLookupGeneration;

    words.clearSelectedWordMeaning();

    expect(words.selectedWordMeaning, isNull);
    expect(words.selectedWordMeaningNotifier.value, isNull);
    expect(words.wordLookupGeneration, before + 1);
    expect(host.rebuilds, 1);
  });
}
