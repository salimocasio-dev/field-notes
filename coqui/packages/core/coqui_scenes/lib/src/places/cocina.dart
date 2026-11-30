import 'package:coqui_contracts/coqui_contracts.dart' show Rng;
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/src/comer/comer.dart';
import 'package:coqui_scenes/src/estufa/estufa.dart';
import 'package:coqui_scenes/src/mesa/mesa.dart';
import 'package:coqui_scenes/src/nevera/nevera.dart';

/// The scenes of place cocina, by id: what makes each. One library, deferred on the web.
final Map<String, Scene Function({Rng? rng})> placeScenes = {
  'comer': ({Rng? rng}) => createComer(),
  'estufa': ({Rng? rng}) => createEstufa(),
  'mesa': ({Rng? rng}) => createMesa(rng: rng),
  'nevera': ({Rng? rng}) => createNevera(),
};
