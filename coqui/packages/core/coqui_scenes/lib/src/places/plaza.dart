import 'package:coqui_contracts/coqui_contracts.dart' show Rng;
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/src/calendario/calendario.dart';
import 'package:coqui_scenes/src/plaza/plaza.dart';
import 'package:coqui_scenes/src/quiosco/quiosco.dart';
import 'package:coqui_scenes/src/reloj/reloj.dart';

/// The scenes of place plaza, by id: what makes each. One library, deferred on the web.
final Map<String, Scene Function({Rng? rng})> placeScenes = {
  'calendario': ({Rng? rng}) => createCalendario(),
  'plaza': ({Rng? rng}) => createPlaza(),
  'quiosco': ({Rng? rng}) => createQuiosco(),
  'reloj': ({Rng? rng}) => createReloj(),
};
