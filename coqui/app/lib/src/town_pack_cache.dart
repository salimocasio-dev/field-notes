/// One load of each Town pack per run of the app.
library;

import 'package:app/src/town_runtime.dart';
import 'package:coqui_content/coqui_content.dart';

/// Caches the in-flight or finished load of each Town pack, by normalized pack code, so the Town and the parts (which
/// run French and Arabic on the Town's pack) share one fetch of its files. A load that fails is dropped, so the next
/// call (a "Try again") asks again. A pack stays cached for the cache's life, so switching back to a language is
/// instant. The app makes one per run; a restart makes a new one.
class TownPackCache {
  TownPackCache(this._load);

  final Future<LoadedTownPack> Function(String packCode) _load;
  final Map<String, Future<LoadedTownPack>> _packs = {};

  /// The pack of [packCode], loaded at most once while it succeeds.
  Future<LoadedTownPack> load(String packCode) {
    final key = tryNormalizeTownPackCode(packCode) ?? packCode;
    final had = _packs[key];
    if (had != null) return had;
    final future = Future<LoadedTownPack>.sync(() => _load(key));
    _packs[key] = future;
    future.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_packs[key], future)) _packs.remove(key);
      },
    );
    return future;
  }
}
