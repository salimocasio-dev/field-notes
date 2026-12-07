import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/play/room_lines.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:flutter_test/flutter_test.dart';

import '../town_shots_support.dart';

TownDialogueRule _rule(String id, String template, {Object? stage}) =>
    TownDialogueRule(id: id, template: template, criteria: {'a1Stage': ?stage});

List<String> _ids(List<TownDialogueRule> rules) => [
  for (final r in rules) r.id,
];

void main() {
  test('isClipRecorded refuses missing, unrecorded and unlisted clips', () {
    final pack = TownShotContent.load('es').pack;

    expect(RoomLines.isClipRecorded(pack, null), isFalse);
    expect(RoomLines.isClipRecorded(pack, '   '), isFalse);
    expect(
      RoomLines.isClipRecorded(pack, 'clip_a', unrecordedClipIds: {'clip_a'}),
      isFalse,
    );
    expect(
      RoomLines.isClipRecorded(pack, 'clip_a', recordedClipIds: {'clip_a'}),
      isTrue,
    );
    expect(
      RoomLines.isClipRecorded(pack, 'clip_b', recordedClipIds: {'clip_a'}),
      isFalse,
    );
    // The fake pack has no audio manifest, so any named clip counts.
    expect(RoomLines.isClipRecorded(pack, 'clip_a'), isTrue);
  });

  group('filterForStageLength', () {
    test('from stage 2 on, drops only rules of a later a1Stage', () {
      final kept = RoomLines.filterForStageLength([
        _rule('now', 'one two three four five six seven eight', stage: 2),
        _rule('later', 'one', stage: 3),
        _rule('unstaged', 'one two'),
      ], activeStageOrder: 2);

      expect(_ids(kept), ['now', 'unstaged']);
    });

    test('at the first stages, keeps lines of six words or fewer', () {
      final kept = RoomLines.filterForStageLength([
        _rule('long', 'one two three four five six seven'),
        _rule('six', 'one two three four five six'),
        _rule('later', 'one', stage: 3),
        _rule('short', 'one'),
      ], activeStageOrder: 1);

      expect(_ids(kept), ['six', 'short']);
    });

    test('with no short line, falls back to shortest first', () {
      final kept = RoomLines.filterForStageLength([
        _rule('nine', 'a b c d e f g h i'),
        _rule('seven', 'a b c d e f g'),
        _rule('eight', 'a b c d e f g h'),
      ], activeStageOrder: 0);

      expect(_ids(kept), ['seven', 'eight', 'nine']);
    });
  });

  group('pickScored', () {
    ({TownDialogueRule rule, int score, bool hasClip}) match(
      String id,
      int score, {
      bool hasClip = false,
    }) => (rule: _rule(id, 'line $id'), score: score, hasClip: hasClip);

    test('has nothing to pick from no matches', () {
      expect(RoomLines.pickScored([], poolKey: 'k'), isNull);
    });

    test('without a deck, takes the first highest score of all matches', () {
      final picked = RoomLines.pickScored([
        match('clipped', 3, hasClip: true),
        match('first_top', 9),
        match('second_top', 9),
      ], poolKey: 'k');

      expect(picked?.id, 'first_top');
    });

    test('with a deck, picks only among the lines that have a clip', () {
      final deck = TownA1LineDeck(rng: FakeRng());
      final matches = [
        match('silent', 20),
        match('clip_one', 1, hasClip: true),
        match('clip_two', 2, hasClip: true),
      ];

      final picked = <String>{
        for (var i = 0; i < 6; i++)
          RoomLines.pickScored(matches, poolKey: 'k', lineDeck: deck)!.id,
      };

      expect(picked, {'clip_one', 'clip_two'});
    });
  });

  test('the TownA1Teacher aliases are the RoomLines functions', () {
    expect(
      identical(TownA1Teacher.isClipRecorded, RoomLines.isClipRecorded),
      isTrue,
    );
    expect(
      identical(
        TownA1Teacher.unrecordedManifestClipIds,
        RoomLines.unrecordedManifestClipIds,
      ),
      isTrue,
    );
    expect(
      identical(TownA1Teacher.spokenItemLabel, RoomLines.spokenItemLabel),
      isTrue,
    );
    expect(
      identical(TownA1Teacher.preferredClipId, RoomLines.preferredClipId),
      isTrue,
    );
    expect(
      identical(
        TownA1Teacher.filterForStageLength,
        RoomLines.filterForStageLength,
      ),
      isTrue,
    );
  });
}
