import 'package:coqui_contracts/coqui_contracts.dart' show Rng;
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/src/comida/comida.dart';
import 'package:coqui_scenes/src/cuenta/cuenta.dart';
import 'package:coqui_scenes/src/entrada/entrada.dart';
import 'package:coqui_scenes/src/pedido/pedido.dart';

/// The scenes of place fonda, by id: what makes each. One library, deferred on the web.
final Map<String, Scene Function({Rng? rng})> placeScenes = {
  'comida': ({Rng? rng}) => createComida(),
  'cuenta': ({Rng? rng}) => createCuenta(),
  'entrada': ({Rng? rng}) => createEntrada(),
  'pedido': ({Rng? rng}) => createPedido(),
};
