import 'package:coqui_contracts/coqui_contracts.dart' show Rng;
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/src/muralla/muralla.dart';
import 'package:coqui_scenes/src/musica/musica.dart';
import 'package:coqui_scenes/src/regalos/regalos.dart';
import 'package:coqui_scenes/src/subida/subida.dart';

/// The scenes of place fuerte, by id: what makes each. One library, deferred on the web.
final Map<String, Scene Function({Rng? rng})> placeScenes = {
  'muralla': ({Rng? rng}) => createMuralla(),
  'musica': ({Rng? rng}) => createMusica(),
  'regalos': ({Rng? rng}) => createRegalos(),
  'subida': ({Rng? rng}) => createSubida(),
};
