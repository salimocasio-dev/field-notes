import 'package:coqui_contracts/coqui_contracts.dart' show Rng;
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/src/cruce/cruce.dart';
import 'package:coqui_scenes/src/esquina/esquina.dart';
import 'package:coqui_scenes/src/parada/parada.dart';
import 'package:coqui_scenes/src/tiendas/tiendas.dart';

/// The scenes of place calle, by id: what makes each. One library, deferred on the web.
final Map<String, Scene Function({Rng? rng})> placeScenes = {
  'cruce': ({Rng? rng}) => createCruce(),
  'esquina': ({Rng? rng}) => createEsquina(),
  'parada': ({Rng? rng}) => createParada(),
  'tiendas': ({Rng? rng}) => createTiendas(),
};
