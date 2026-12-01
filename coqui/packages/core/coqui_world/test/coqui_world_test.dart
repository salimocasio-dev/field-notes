import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:test/test.dart';

class _MemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> _values = <String, String>{};

  @override
  String? read(String key) => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }
}

class _FixedClock implements Clock {
  _FixedClock(this._nowMs);

  final int _nowMs;

  @override
  int nowMs() => _nowMs;
}

void main() {
  test('coqui_contracts and coqui_progress dev wiring smoke check', () {
    final rngA = Mulberry32(1);
    final rngB = Mulberry32(1);
    expect(rngA.next(), rngB.next());

    final store = PalabrasStore(
      _MemoryKeyValueStore(),
      _FixedClock(1_700_000_000_000),
    );
    expect(store.streak, 0);
  });
}
