import 'package:coqui_contracts/coqui_contracts.dart' show Rng;
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/src/bano/bano.dart';
import 'package:coqui_scenes/src/cuarto/cuarto.dart';
import 'package:coqui_scenes/src/noche/noche.dart';
import 'package:coqui_scenes/src/sala_dia/sala_dia.dart';

/// The scenes of place casa2, by id: what makes each. One library, deferred on the web.
final Map<String, Scene Function({Rng? rng})> placeScenes = {
  'bano': ({Rng? rng}) => createBano(),
  'cuarto': ({Rng? rng}) => createCuarto(),
  'noche': ({Rng? rng}) => createNoche(),
  'sala_dia': ({Rng? rng}) => createSalaDia(),
};
