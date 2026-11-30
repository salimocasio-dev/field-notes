import 'package:coqui_contracts/coqui_contracts.dart' show Rng;
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/src/caja/caja.dart';
import 'package:coqui_scenes/src/estantes/estantes.dart';
import 'package:coqui_scenes/src/frutas/frutas.dart';
import 'package:coqui_scenes/src/mostrador/mostrador.dart';

/// The scenes of place colmado, by id: what makes each. One library, deferred on the web.
final Map<String, Scene Function({Rng? rng})> placeScenes = {
  'caja': ({Rng? rng}) => createCaja(),
  'estantes': ({Rng? rng}) => createEstantes(),
  'frutas': ({Rng? rng}) => createFrutas(),
  'mostrador': ({Rng? rng}) => createMostrador(),
};
