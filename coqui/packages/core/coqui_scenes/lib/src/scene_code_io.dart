import 'package:coqui_contracts/coqui_contracts.dart' show Rng;
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/src/places/calle.dart' as calle;
import 'package:coqui_scenes/src/places/casa.dart' as casa;
import 'package:coqui_scenes/src/places/casa2.dart' as casa2;
import 'package:coqui_scenes/src/places/cocina.dart' as cocina;
import 'package:coqui_scenes/src/places/colmado.dart' as colmado;
import 'package:coqui_scenes/src/places/fonda.dart' as fonda;
import 'package:coqui_scenes/src/places/fuerte.dart' as fuerte;
import 'package:coqui_scenes/src/places/parque.dart' as parque;
import 'package:coqui_scenes/src/places/playa.dart' as playa;
import 'package:coqui_scenes/src/places/plaza.dart' as plaza;
import 'package:coqui_scenes/src/scene_places.dart';

// Phone, desktop and VM tests: every place library is linked in and its code is always there, so nothing is downloaded.
// (The web build defers them: scene_code_web.dart.)

/// Makes [placeId]'s scenes' code available: it already is, so this completes at once.
Future<void> loadPlaceScenes(String placeId) => Future<void>.value();

/// Whether [placeId]'s scenes' code is available: always, here.
bool placeScenesLoaded(String placeId) => true;

final Map<String, Scene Function({Rng? rng})> _all = {
  ...calle.placeScenes,
  ...casa.placeScenes,
  ...casa2.placeScenes,
  ...cocina.placeScenes,
  ...colmado.placeScenes,
  ...fonda.placeScenes,
  ...fuerte.placeScenes,
  ...parque.placeScenes,
  ...playa.placeScenes,
  ...plaza.placeScenes,
};

/// What makes a scene: it is given the game's one random source (`rng`, the story runner's), which a scene that draws
/// random numbers draws from. A scene that draws none ignores it. The scenes by id, in the order of `scenePlaces`.
final Map<String, Scene Function({Rng? rng})> sceneRegistry = Map.unmodifiable({
  for (final id in scenePlaces.keys) id: _all[id]!,
});
