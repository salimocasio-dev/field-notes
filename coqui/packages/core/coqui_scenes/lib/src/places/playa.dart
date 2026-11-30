import 'package:coqui_contracts/coqui_contracts.dart' show Rng;
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/src/cielo/cielo.dart';
import 'package:coqui_scenes/src/orilla/orilla.dart';
import 'package:coqui_scenes/src/ropa/ropa.dart';
import 'package:coqui_scenes/src/sombrilla/sombrilla.dart';

/// The scenes of place playa, by id: what makes each. One library, deferred on the web.
final Map<String, Scene Function({Rng? rng})> placeScenes = {
  'cielo': ({Rng? rng}) => createCielo(),
  'orilla': ({Rng? rng}) => createOrilla(),
  'ropa': ({Rng? rng}) => createRopa(),
  'sombrilla': ({Rng? rng}) => createSombrilla(),
};
