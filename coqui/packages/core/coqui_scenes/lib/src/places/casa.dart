import 'package:coqui_contracts/coqui_contracts.dart' show Rng;
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/src/balcon/balcon.dart';
import 'package:coqui_scenes/src/frente/frente.dart';
import 'package:coqui_scenes/src/patio/patio.dart';
import 'package:coqui_scenes/src/sala/sala.dart';

/// The scenes of place casa, by id: what makes each. One library, deferred on the web.
final Map<String, Scene Function({Rng? rng})> placeScenes = {
  'balcon': ({Rng? rng}) => createBalcon(rng: rng),
  'frente': ({Rng? rng}) => createFrente(),
  'patio': ({Rng? rng}) => createPatio(rng: rng),
  'sala': ({Rng? rng}) => createSala(rng: rng),
};
