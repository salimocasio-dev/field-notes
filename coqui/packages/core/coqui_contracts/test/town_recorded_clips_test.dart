import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

/// A pack that implements only [TownPack]. Every member the test does not
/// read is answered by [noSuchMethod].
class _PlainPack implements TownPack {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A pack that also says which clips are recorded.
class _RecordingPack implements TownPack, RecordedClipsTownPack {
  _RecordingPack(this.recordedClipIds);

  @override
  final Set<String> recordedClipIds;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('TownPackRecordedClips', () {
    test('is null for a pack that implements only TownPack', () {
      final TownPack pack = _PlainPack();
      expect(pack.recordedClipIds, isNull);
    });

    test('returns the set of a pack that implements RecordedClipsTownPack', () {
      final TownPack pack = _RecordingPack({'a', 'b'});
      expect(pack.recordedClipIds, {'a', 'b'});
    });

    test('an empty set stays an empty set, not null', () {
      final TownPack pack = _RecordingPack({});
      expect(pack.recordedClipIds, isNotNull);
      expect(pack.recordedClipIds, isEmpty);
    });
  });
}
