import 'package:coqui_contracts/coqui_contracts.dart' show Rng;
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/src/banco/banco.dart';
import 'package:coqui_scenes/src/camino/camino.dart';
import 'package:coqui_scenes/src/campo/campo.dart';
import 'package:coqui_scenes/src/lago/lago.dart';

/// The scenes of place parque, by id: what makes each. One library, deferred on the web.
final Map<String, Scene Function({Rng? rng})> placeScenes = {
  'banco': ({Rng? rng}) => createBanco(),
  'camino': ({Rng? rng}) => createCamino(rng: rng),
  'campo': ({Rng? rng}) => createCampo(),
  'lago': ({Rng? rng}) => createLago(rng: rng),
};
