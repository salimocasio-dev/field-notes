import 'package:coqui_contracts/coqui_contracts.dart' show Rng;
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/src/places/calle.dart' deferred as calle;
import 'package:coqui_scenes/src/places/casa.dart' deferred as casa;
import 'package:coqui_scenes/src/places/casa2.dart' deferred as casa2;
import 'package:coqui_scenes/src/places/cocina.dart' deferred as cocina;
import 'package:coqui_scenes/src/places/colmado.dart' deferred as colmado;
import 'package:coqui_scenes/src/places/fonda.dart' deferred as fonda;
import 'package:coqui_scenes/src/places/fuerte.dart' deferred as fuerte;
import 'package:coqui_scenes/src/places/parque.dart' deferred as parque;
import 'package:coqui_scenes/src/places/playa.dart' deferred as playa;
import 'package:coqui_scenes/src/places/plaza.dart' deferred as plaza;
import 'package:coqui_scenes/src/scene_places.dart';

// The web build: each place library is deferred, so its scenes' code is a separate file the browser downloads the first
// time a sheet of that place is loaded (`loadSheet` calls [loadPlaceScenes]).

typedef _Maker = Scene Function({Rng? rng});

// How each place library is requested.
final Map<String, Future<void> Function()> _libraries = {
  'calle': () => calle.loadLibrary(),
  'casa': () => casa.loadLibrary(),
  'casa2': () => casa2.loadLibrary(),
  'cocina': () => cocina.loadLibrary(),
  'colmado': () => colmado.loadLibrary(),
  'fonda': () => fonda.loadLibrary(),
  'fuerte': () => fuerte.loadLibrary(),
  'parque': () => parque.loadLibrary(),
  'playa': () => playa.loadLibrary(),
  'plaza': () => plaza.loadLibrary(),
};

// What each place library holds; read only once that library is loaded.
final Map<String, Map<String, _Maker> Function()> _scenesOf = {
  'calle': () => calle.placeScenes,
  'casa': () => casa.placeScenes,
  'casa2': () => casa2.placeScenes,
  'cocina': () => cocina.placeScenes,
  'colmado': () => colmado.placeScenes,
  'fonda': () => fonda.placeScenes,
  'fuerte': () => fuerte.placeScenes,
  'parque': () => parque.placeScenes,
  'playa': () => playa.placeScenes,
  'plaza': () => plaza.placeScenes,
};

// One future per place: in flight or complete. A failed one is removed, so a later call asks again.
final Map<String, Future<void>> _loads = {};
final Set<String> _loaded = {};

/// Makes [placeId]'s scenes' code available: downloads that place's library the first time. A place id with no library
/// completes at once. When the download fails the future fails, and a later call tries again.
Future<void> loadPlaceScenes(String placeId) {
  final library = _libraries[placeId];
  if (library == null) return Future<void>.value();
  return _loads[placeId] ??= _load(placeId, library);
}

Future<void> _load(String placeId, Future<void> Function() library) async {
  // lets the caller store this future before anything below can remove it
  await Future<void>.value();
  try {
    await library();
    _loaded.add(placeId);
  } catch (_) {
    _loads.remove(placeId);
    rethrow;
  }
}

/// Whether [placeId]'s scenes' code is available (true for a place id with no library).
bool placeScenesLoaded(String placeId) =>
    !_libraries.containsKey(placeId) || _loaded.contains(placeId);

_Maker _maker(String id) {
  final place = scenePlaces[id]!;
  return ({Rng? rng}) {
    if (!placeScenesLoaded(place)) {
      throw StateError(
        '$id: its place "$place" is not loaded yet (call loadSheet or loadPlaceScenes first)',
      );
    }
    return _scenesOf[place]!()[id]!(rng: rng);
  };
}

/// What makes a scene: it is given the game's one random source (`rng`, the story runner's), which a scene that draws
/// random numbers draws from. A scene that draws none ignores it. The scenes by id, in the order of `scenePlaces`;
/// making one throws a [StateError] until its place is loaded.
final Map<String, Scene Function({Rng? rng})> sceneRegistry = Map.unmodifiable({
  for (final id in scenePlaces.keys) id: _maker(id),
});
