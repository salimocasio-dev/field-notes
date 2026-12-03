import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';

/// A progress store without [CheckProgressStore] that forces the key-value
/// fallback while still supporting A1 completion.
class LegacyProgressStore implements ProgressStore, LevelProgressStore {
  final _levels = FakeProgressStore();

  @override
  String get cefrLevel => _levels.cefrLevel;

  @override
  bool get a1Done => _levels.a1Done;

  @override
  void markA1Done() => _levels.markA1Done();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
