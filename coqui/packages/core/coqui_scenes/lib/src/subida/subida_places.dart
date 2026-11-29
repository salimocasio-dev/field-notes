// Every place El camino al fuerte uses, read from its sheet (docs/proyecto/pixel/subida-sheet.json, SceneSheet) once:
// the 37 spots (camino1..4, camino_lado, ante_puerta, junto_puerta, entra, puerta_abuela, muro_coqui,
// gancho_muralla, gancho_puerta, gancho_bandera, bandera, arbol, canasta, junto_carmen, cartel, piedra, luis_cartel,
// junto_cartel, sale_grama, mesa_comida, mesa_jugos, comida, jugos, hamaca, hamaca_dentro, grama1..3, bola,
// faroles1..3, bajo_arbol1..2), the thing boxes (puerta, muralla, grama, bandera, cartel, cartel_quien,
// cartel_cuando, canasta, comida, jugos, hamaca, faroles), the view (wide, x0 22), the depth rule, and the shadows.
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/src/subida/subida_set.dart';

/// A place on the picture: its world point, its screen point (the projection, not rounded) and its depth.
typedef SubidaAt = ({
  double x,
  double y,
  double z,
  double sx,
  double sy,
  double d,
});

/// El camino al fuerte's places, from its sheet.
class SubidaPlaces {
  SubidaPlaces(this.sheet) : e = subidaEngine();

  final SceneSheet sheet;

  /// The engine of the picture, for its projection.
  final PpEngine e;

  /// Whether the sheet names spot [name].
  bool has(String name) => sheet.spots.containsKey(name);

  /// The world point of spot [name]; a spot the sheet does not name throws [SheetError].
  List<double> world(String name) {
    final s = sheet.spot(name);
    return s.world ??
        (throw SheetError('spot $name is not drawn (it has no world point)'));
  }

  /// A world point with its projection.
  SubidaAt atWorld(num x, num y, num z) {
    final p = e.project(x, y, z);
    return (
      x: x.toDouble(),
      y: y.toDouble(),
      z: z.toDouble(),
      sx: p.sx,
      sy: p.sy,
      d: p.d,
    );
  }

  /// A `(u, v, z)` point with its projection.
  SubidaAt atUv(num u, num v, num z) =>
      atWorld((u + v) / e.R2, (v - u) / e.R2, z);

  /// Spot [name], with its projection.
  SubidaAt at(String name) {
    final w = world(name);
    return atWorld(w[0], w[1], w[2]);
  }

  /// The world point at height [z] under screen point `(sx, sy)` (pp-engine.js project, inverted on plane `z`).
  SubidaAt fromScreen(num sx, num sy, num z) {
    final u = (sx - e.OX) / e.S;
    final v = (sy - e.OY + z * e.COS * e.S) / (e.S * e.SIN);
    return atUv(u, v, z);
  }

  /// The view [name] as `cam`: `[x, y, w, h]`.
  List<num> view(String name) => sheet.view(name).cam;

  /// The screen box `[x, y, w, h]` of thing [id] (set or sprite thing).
  List<int> box(String id) =>
      sheet.thing(id).box ?? (throw SheetError('thing $id has no box'));

  /// The screen box `[x, y, w, h]` of spot [name].
  List<int> spotBox(String name) {
    final spots = sheet.raw['spots'];
    if (spots is Map && spots[name] is Map) {
      final b = (spots[name] as Map)['box'];
      if (b is List && b.length == 4) {
        return [for (final n in b) (n as num).toInt()];
      }
    }
    throw SheetError('spot $name has no box');
  }

  /// front.bias: how much nearer than a character's feet a set pixel must be to hide it.
  double get bias => sheet.front.bias;

  /// The shadow radius of [character], or null if none.
  double? radius(String character, {bool isChild = false}) {
    final direct = sheet.shadows.byCharacter[character];
    if (direct != null) return direct;
    if (character == 'pepe') {
      return sheet.shadows.byCharacter['don_pepe'];
    }
    return isChild
        ? sheet.shadows.radius['ninos']
        : sheet.shadows.radius['adultos'];
  }

  /// Whether a spot casts no shadow (`shadows.none`).
  bool noShadow(String spot) => sheet.shadows.none.contains(spot);

  /// The spots of group [name].
  List<String> group(String name) =>
      sheet.groups[name] ?? (throw SheetError('no group $name'));
}
