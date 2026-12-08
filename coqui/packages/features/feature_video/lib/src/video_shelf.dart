/// The learner's saved videos and playlists, in feature_video's own storage.
library;

import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_video/src/video_store_changes.dart';

/// feature_video's storage namespace.
const videoStorageSpace = 'video';

enum SavedKind { video, playlist }

class SavedItem {
  const SavedItem({
    required this.kind,
    required this.id,
    required this.savedAt,
  });

  final SavedKind kind;
  final String id;

  /// Milliseconds since the epoch.
  final int savedAt;

  Map<String, Object> toJson() => {
    'kind': kind.name,
    'id': id,
    'savedAt': savedAt,
  };
}

/// A JSON list under one key. Saved items ignore the registry kill switch.
class VideoShelf {
  VideoShelf(this._store);

  final KeyValueStore _store;
  static const _key = 'saved';

  List<SavedItem> read() {
    final raw = _store.read(_key);
    if (raw == null) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return [
        for (final e in list)
          if (e is Map && e['id'] is String && e['id'] != '')
            SavedItem(
              kind: e['kind'] == 'playlist'
                  ? SavedKind.playlist
                  : SavedKind.video,
              id: e['id'] as String,
              savedAt: e['savedAt'] is num ? (e['savedAt'] as num).toInt() : 0,
            ),
      ];
    } on FormatException {
      return const [];
    }
  }

  /// Saves once: the same kind and id again changes nothing.
  Future<List<SavedItem>> save(SavedKind kind, String id, int nowMs) async {
    final items = read();
    if (items.any((i) => i.kind == kind && i.id == id)) return items;
    final next = [...items, SavedItem(kind: kind, id: id, savedAt: nowMs)];
    await _write(next);
    notifyVideoStoreChanged(_store);
    return next;
  }

  Future<List<SavedItem>> remove(SavedKind kind, String id) async {
    final items = read();
    final next = [
      for (final i in items)
        if (!(i.kind == kind && i.id == id)) i,
    ];
    if (next.length == items.length) return items;
    await _write(next);
    notifyVideoStoreChanged(_store);
    return next;
  }

  Future<void> _write(List<SavedItem> items) =>
      _store.write(_key, jsonEncode([for (final i in items) i.toJson()]));
}
