/// The learner's own subtitle track per video, in feature_video's storage.
library;

import 'package:coqui_contracts/coqui_contracts.dart';

/// Keeps the raw `.srt` or `.vtt` text the learner imported, one key per
/// video (`transcript.<videoId>`). The text is parsed when it is read, so a
/// better parser later improves old tracks too.
class TranscriptStore {
  TranscriptStore(this._store);

  final KeyValueStore _store;

  static String keyFor(String videoId) => 'transcript.$videoId';

  /// The saved text, or null when the learner has none for [videoId].
  String? read(String videoId) {
    final v = _store.read(keyFor(videoId));
    return v == null || v.trim().isEmpty ? null : v;
  }

  Future<void> save(String videoId, String raw) =>
      _store.write(keyFor(videoId), raw);

  /// Removes the track. A store that cannot delete is given an empty text,
  /// which [read] reports as none.
  Future<void> remove(String videoId) {
    final s = _store;
    if (s is DeletableKeyValueStore) {
      return (s as DeletableKeyValueStore).delete(keyFor(videoId));
    }
    return _store.write(keyFor(videoId), '');
  }
}
