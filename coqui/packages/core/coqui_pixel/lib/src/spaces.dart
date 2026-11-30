// The spaces and views of a frame-2 sheet (page 26, section 2, approved Nov 29 2026): a scene holds one or more drawn
// spaces, each with named views at zoom 1, 2 or 3. Both readers, [Sheet] (the old scenes as they move over) and
// [SceneSheet] (the new scenes), read the same part with this, and each keeps its own shapes for the spots, things,
// front and shadows a space holds (`Sheet.space`, `SceneSheet.space`).
//
// A sheet without `frame: 2` is an old scene: neither reader looks at its `spaces`, `start` or `old_views`.

import 'dart:math' as math;

import 'package:coqui_pixel/src/camera.dart';
import 'package:coqui_pixel/src/sheet.dart' show SheetError;

/// The kinds of space (page 26, section 2): `set`, a place built in the engine at `S = 26`; `near`, the same place
/// nearer, built at `S = 52` or `78`; `close`, a close-up drawn as pixel art, 1:1.
const List<String> spaceKinds = ['set', 'near', 'close'];

/// Whether a sheet's decoded JSON is a frame-2 sheet (`"frame": 2`). Anything else is read as today.
bool isFrame2(Map<String, dynamic> sheet) => sheet['frame'] == 2;

Map<String, dynamic> _o(Object? v, String at) => v is Map<String, dynamic>
    ? v
    : throw SheetError('$at: an object was expected, found $v');

List<double> _nums(Object? v, String at, int length) {
  if (v is! List || v.length != length || v.any((x) => x is! num)) {
    throw SheetError('$at: $length numbers were expected, found $v');
  }
  return [for (final x in v) (x as num).toDouble()];
}

int _whole(Object? v, String at) {
  if (v is! num || v != v.roundToDouble()) {
    throw SheetError('$at: a whole number was expected, found $v');
  }
  return v.toInt();
}

String _str(Object? v) => v == null ? '' : '$v';

// JavaScript: Math.round (the camera's rounding)
int _round(num v) => (v + 0.5).floor();

/// One view of a space (`spaces.<space>.views.<name>`): a centre and a zoom of 1, 2 or 3. The centre is a world point
/// ([world]) in a `set` or `near` space, a screen point of the space ([screen]) in a `close` one.
class SpaceView {
  SpaceView._(
    this.space,
    this.name,
    this.zoom,
    this.world,
    this.screen,
    this.what,
    this.raw,
  );

  /// The space it is of, and its own name in it.
  final String space, name;
  final int zoom;
  final List<double>? world, screen;
  final String what;
  final Map<String, dynamic> raw;

  /// Its full name, `space.view` (`casa.puerta`).
  String get id => '$space.$name';

  @override
  String toString() => 'SpaceView($id, zoom $zoom)';
}

/// One drawn space (`spaces.<name>`): its [kind], its size ([w] × [h], at least 216 × 384), and for a `set` or `near`
/// space the engine's origin and scale ([originX], [originY], [s]); its views.
class StorySpace {
  StorySpace._(
    this.name,
    this.kind,
    this.w,
    this.h,
    this.originX,
    this.originY,
    this.s,
    this.views,
    this.raw,
  );

  final String name, kind;
  final int w, h;

  /// The engine's origin and scale; null for a `close` space, which is not built in the engine.
  final double? originX, originY, s;
  final Map<String, SpaceView> views;

  /// The space as written: its `spots`, `things`, `front` and `shadows` are each reader's to type.
  final Map<String, dynamic> raw;

  /// Built in the engine (`set` or `near`), not drawn 1:1.
  bool get built => kind != 'close';

  /// The view [name] of this space; one it does not have throws [SheetError].
  SpaceView view(String name) =>
      views[name] ?? (throw SheetError('space ${this.name}: no view "$name"'));

  /// The screen point of the space a view is centred on: a `close` view's own point, a `set` or `near` view's world
  /// point projected by the space's origin and scale (pp-engine.js: project, the engine's own numbers).
  ({double x, double y}) centreOf(SpaceView v) {
    final sc = v.screen;
    if (sc != null) return (x: sc[0], y: sc[1]);
    final p = v.world!;
    final u = (p[0] - p[1]) / math.sqrt2, d = (p[0] + p[1]) / math.sqrt2;
    return (
      x: w / 2 + originX! + u * s!,
      y: h / 2 + originY! + (d * .5 - p[2] * (math.sqrt(3) / 2)) * s!,
    );
  }

  /// The camera value of view [v] in [frame]: the frame divided by the view's zoom, centred on the view's point and
  /// kept inside the space (`viewAt` with the frame size and the space size).
  List<int> camOf(SpaceView v, StoryFrame frame) {
    final c = centreOf(v);
    return viewAt(
      c.x,
      c.y,
      v.zoom,
      picW: w,
      picH: h,
      frameW: frame.w,
      frameH: frame.h,
    );
  }

  /// The safe box of view [v], `x`, `y`, `w`, `h` on the space: 180 × 288 divided by its zoom, centred on its point in
  /// whole pixels, NOT kept inside the space (the checker asks whether it is).
  ({int x, int y, int w, int h}) safeBoxOf(SpaceView v) {
    final c = centreOf(v), sw = safeW ~/ v.zoom, sh = safeH ~/ v.zoom;
    return (x: _round(c.x - sw / 2), y: _round(c.y - sh / 2), w: sw, h: sh);
  }
}

/// A frame-2 sheet's spaces (page 26, section 2): [spaces], the view a scene starts on ([start], `space.view`), and
/// [oldViews], each of the scene's old view names and the new view it goes to.
class SheetSpaces {
  SheetSpaces._(this.spaces, this.start, this.oldViews);

  /// The frame number of a sheet read with spaces.
  static const int frame = 2;

  /// A frame-2 sheet's spaces, from the whole sheet's decoded JSON ([at] names where, in errors); null for a sheet
  /// without `frame: 2`. Throws [SheetError] for a part of another shape: a kind that is not `set`, `near` or `close`,
  /// a size that is not two whole numbers, a built space with no origin or scale, a zoom that is not 1, 2 or 3, a view
  /// with no centre of its space's kind.
  static SheetSpaces? read(Map<String, dynamic> m, [String at = r'$']) {
    if (!isFrame2(m)) return null;
    final raw = _o(
      m.containsKey('spaces')
          ? m['spaces']
          : throw SheetError('$at: a frame-2 sheet has "spaces"'),
      '$at.spaces',
    );
    if (raw.isEmpty) throw SheetError('$at.spaces: no space');
    final spaces = <String, StorySpace>{};
    for (final e in raw.entries) {
      final a = '$at.spaces.${e.key}';
      if (e.key.contains('.')) {
        throw SheetError('$a: a space name has no "."');
      }
      final sp = _o(e.value, a);
      final kind = _str(sp['kind']);
      if (!spaceKinds.contains(kind)) {
        throw SheetError('$a.kind: set, near or close, not "$kind"');
      }
      final size = sp['size'];
      if (size is! List || size.length != 2) {
        throw SheetError('$a.size: two whole numbers were expected');
      }
      final w = _whole(size[0], '$a.size[0]'),
          h = _whole(size[1], '$a.size[1]');
      final built = kind != 'close';
      final origin = built || sp.containsKey('origin')
          ? _nums(sp['origin'], '$a.origin', 2)
          : null;
      final s = built || sp.containsKey('s')
          ? (sp['s'] is num
                ? (sp['s'] as num).toDouble()
                : throw SheetError('$a.s: a number was expected'))
          : null;
      final views = <String, SpaceView>{};
      for (final v in _o(
        sp['views'] ?? const <String, dynamic>{},
        '$a.views',
      ).entries) {
        final va = '$a.views.${v.key}';
        if (v.key.contains('.')) {
          throw SheetError('$va: a view name has no "."');
        }
        final vm = _o(v.value, va);
        final zoom = _whole(vm['zoom'], '$va.zoom');
        if (!viewZooms.contains(zoom)) {
          throw SheetError('$va.zoom: 1, 2 or 3, not $zoom');
        }
        final world = vm.containsKey('world')
            ? _nums(vm['world'], '$va.world', 3)
            : null;
        final screen = vm.containsKey('screen')
            ? _nums(vm['screen'], '$va.screen', 2)
            : null;
        if (built ? world == null : screen == null) {
          throw SheetError(
            '$va: a view of a $kind space is centred on a '
            '${built ? 'world' : 'screen'} point',
          );
        }
        views[v.key] = SpaceView._(
          e.key,
          v.key,
          zoom,
          built ? world : null,
          built ? null : screen,
          _str(vm['what']),
          vm,
        );
      }
      if (views.isEmpty) throw SheetError('$a.views: no view');
      spaces[e.key] = StorySpace._(
        e.key,
        kind,
        w,
        h,
        origin?[0],
        origin?[1],
        s,
        views,
        sp,
      );
    }
    final start = m['start'];
    if (start is! String) {
      throw SheetError('$at.start: a view\'s name, "space.view"');
    }
    final old = _o(
      m['old_views'] ?? const <String, dynamic>{},
      '$at.old_views',
    );
    return SheetSpaces._(spaces, start, {
      for (final e in old.entries) e.key: _str(e.value),
    });
  }

  final Map<String, StorySpace> spaces;
  final String start;

  /// `old_views`: each old view's name and the new view's (`"puerta": "casa.puerta"`).
  final Map<String, String> oldViews;

  /// The space [name]; one the sheet does not have throws [SheetError].
  StorySpace space(String name) =>
      spaces[name] ?? (throw SheetError('no space "$name"'));

  /// The view a `cam` step names (page 26, section 2, "Names"): `space.view`; a bare view name inside the space
  /// [inSpace]; or else one of the scene's old view names, through [oldViews]. One it cannot find throws [SheetError].
  SpaceView view(String name, {String? inSpace}) {
    final dot = name.indexOf('.');
    if (dot >= 0) {
      return space(name.substring(0, dot)).view(name.substring(dot + 1));
    }
    final here = inSpace == null ? null : spaces[inSpace]?.views[name];
    if (here != null) return here;
    final to = oldViews[name];
    if (to != null && to.contains('.')) return view(to);
    throw SheetError(
      'no view "$name"${inSpace == null ? '' : ' in space $inSpace'}',
    );
  }

  /// The view a scene starts on.
  SpaceView get startView => view(start);

  /// The space a scene starts in: its spots, things, front and shadows are the sheet's own when it gives none at the
  /// top level.
  StorySpace get startSpace => space(startView.space);

  /// The checker of page 26, section 2: what is wrong with these spaces, in words; empty when nothing is. It fails:
  ///
  /// - a space smaller than the largest frame, 216 × 384;
  /// - a view whose safe box (180 × 288 divided by its zoom, centred on its point) is not inside its space;
  /// - an old view left unmapped: a name of [oldNames] (the scene's views of today) with no entry in [oldViews], or an
  ///   entry that names no view of the sheet.
  ///
  /// It fails a [start] that names no view too.
  List<String> problems({Iterable<String> oldNames = const []}) {
    final out = <String>[];
    for (final sp in spaces.values) {
      if (sp.w < frameMaxW || sp.h < frameMaxH) {
        out.add(
          'space ${sp.name} is ${sp.w} x ${sp.h}, smaller than the largest frame, '
          '$frameMaxW x $frameMaxH',
        );
      }
      for (final v in sp.views.values) {
        final b = sp.safeBoxOf(v);
        if (b.x < 0 || b.y < 0 || b.x + b.w > sp.w || b.y + b.h > sp.h) {
          out.add(
            'view ${v.id}: its safe box, ${b.w} x ${b.h} at (${b.x}, ${b.y}), is not '
            'inside its space, ${sp.w} x ${sp.h}',
          );
        }
      }
    }
    bool names(String id) {
      try {
        view(id);
        return id.contains('.');
      } on SheetError {
        return false;
      }
    }

    if (!names(start)) out.add('start "$start" names no view "space.view"');
    for (final old in {...oldNames, ...oldViews.keys}) {
      final to = oldViews[old];
      if (to == null) {
        out.add('old view "$old" is not mapped in old_views');
      } else if (!names(to)) {
        out.add('old view "$old" is mapped to "$to", which names no view');
      }
    }
    return out;
  }

  /// [problems], thrown as one [SheetError] when there are any.
  void check({Iterable<String> oldNames = const []}) {
    final p = problems(oldNames: oldNames);
    if (p.isNotEmpty) throw SheetError(p.join('; '));
  }
}

/// The sheet [m] (its decoded JSON, as written) as a reader reads one of its spaces, [sp]: the space's own scale,
/// origin and size, the largest frame as its view, its `spots` and `things` (none when it gives none), and its `front`
/// and `shadows` (the sheet's top-level ones when it gives none, else [emptyFront] and no shadows).
///
/// With [fill] (the whole sheet, read as its start space): every part the sheet gives at the top level is kept, and
/// only what it leaves out is the space's. Without it (one space): the space's parts replace the sheet's, the sheet has
/// no `views` of the old shape, and each part of [sheetWide] (the parts that name spots, views or things of the whole
/// sheet) is given as [sheetWide]'s empty value.
Map<String, dynamic> spaceAsSheet(
  Map<String, dynamic> m,
  StorySpace sp, {
  required bool fill,
  required Map<String, dynamic> emptyFront,
  Map<String, Object> sheetWide = const {},
}) {
  final r = sp.raw;
  final own = <String, dynamic>{
    'S': sp.s ?? m['S'] ?? 26,
    'origin': {'originX': sp.originX ?? 0, 'originY': sp.originY ?? 0},
    'picture': [sp.w, sp.h],
    'view': [frameMaxW, frameMaxH],
    'spots': r['spots'] ?? <String, dynamic>{},
    'things': r['things'] ?? <String, dynamic>{},
    'front': r['front'] ?? m['front'] ?? emptyFront,
    'shadows': r['shadows'] ?? m['shadows'] ?? <String, dynamic>{},
  };
  if (fill) {
    own['views'] = <String, dynamic>{};
    return {...own, ...m};
  }
  return {...m, ...sheetWide, ...own, 'views': <String, dynamic>{}};
}
