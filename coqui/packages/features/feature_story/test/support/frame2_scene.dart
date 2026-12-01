// TEST-ONLY. A frame-2 scene (page 26) that no scene of coqui_scenes is yet: two spaces drawn as flat pixel art, with
// their views, and the frog on them. The tests of the bigger frame play on it.
// The scene's own names are kept as in the old code (page 12, section 4).
// ignore_for_file: non_constant_identifier_names

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_story/src/screen/scene_frame.dart';

import '../../tool/stand_in_scene.dart';

/// The sheet's decoded JSON: `casa` (240 × 384) with a view at each zoom and a second one at 2× to pan to, and `sala`
/// (216 × 384). Two old view names reach the new views.
Map<String, dynamic> frame2SheetJson() => {
  'scene': 'prueba',
  'made': 'test/support/frame2_scene.dart',
  'frame': 2,
  'pairPicture': [196, 104],
  'rules': <String, dynamic>{},
  'setKey': {'params': <String, dynamic>{}, 'key': '', 'baked': <dynamic>[]},
  'lugar': <String, dynamic>{},
  'remap': <dynamic>[],
  'pictures': <String, dynamic>{},
  'level': <dynamic>[],
  'clips': <String, dynamic>{},
  'dropped': <dynamic>[],
  'code': <dynamic>[],
  'spaces': {
    'casa': {
      'kind': 'set',
      'size': [240, 384],
      'origin': [0, 0],
      's': 26,
      'views': {
        'wide': {
          'world': [0, 0, 0],
          'zoom': 1,
          'what': 'the whole house',
        },
        'puerta': {
          'world': [-2, 2, 3],
          'zoom': 2,
          'what': 'the door at 2x',
        },
        'ventana': {
          'world': [2, -2, -3],
          'zoom': 2,
          'what': 'the window at 2x, down and across from the door',
        },
        'llave': {
          'world': [1, 0, 1],
          'zoom': 3,
          'what': 'the key at 3x',
        },
      },
    },
    'sala': {
      'kind': 'set',
      'size': [216, 384],
      'origin': [0, 0],
      's': 26,
      'views': {
        'wide': {
          'world': [0, 0, 0],
          'zoom': 1,
          'what': 'the living room',
        },
      },
    },
  },
  'start': 'casa.wide',
  'old_views': {'wide': 'casa.wide', 'puerta': 'casa.puerta'},
};

Sheet frame2Sheet() => Sheet.fromJson(frame2SheetJson());

/// A space's flat colours, as `0xFFBBGGRR`: the sky, the ground of the stage, the nearer ground of the band, and a line
/// where the band's ground begins.
typedef SpaceColours = ({int sky, int ground, int near, int edge});

const Map<String, SpaceColours> frame2Colours = {
  'casa': (
    sky: 0xFFE8C48C,
    ground: 0xFF5AA85A,
    near: 0xFF3C7C46,
    edge: 0xFF285030,
  ),
  'sala': (
    sky: 0xFF8CB4DC,
    ground: 0xFF46648C,
    near: 0xFF324664,
    edge: 0xFF1E2A3C,
  ),
};

/// The rows of a space where the stage's ground begins and where the nearer ground does.
const int groundRow = 176, nearRow = 262;

/// The colour of a card's picture, by the answer's key.
const Map<String, int> cardColours = {
  'a': 0xFF3C44E8,
  'b': 0xFF489A2E,
  'c': 0xFFE6863A,
};

/// Where the frog starts: on the stage's ground, in the space's pixels.
({int x, int y, num scale}) frame2Frog() => (x: 104, y: 205, scale: 1);

class Frame2Scene extends StandInScene {
  Frame2Scene({SheetSpaces? spaces, super.acts, super.talk})
    : spaces = spaces ?? frame2Sheet().spaces!,
      // no old views at all: a frame-2 scene is not read through `CAM`
      super(cam: {});

  final SheetSpaces spaces;

  /// The space of every frame drawn, as the world named it.
  final List<String> drawnSpaces = [];

  /// Every answer card the scene was asked to draw: `[x, y, w, h]`.
  final List<List<num>> cardBoxes = [];

  StorySpace get _space =>
      spaces.space(host.W['space'] as String? ?? spaces.startView.space);

  @override
  int get SW => _space.w;
  @override
  int get SH => _space.h;

  @override
  String setKey(Map<String, dynamic> W) => 'k.${W['space']}';

  @override
  void buildSet(PpEngine e, PpBuild b, Map<String, dynamic> W) {
    final c = frame2Colours[W['space'] as String]!;
    for (var y = 0; y < e.H; y++) {
      final colour = y < groundRow
          ? c.sky
          : y < nearRow
          ? c.ground
          : y < nearRow + 2
          ? c.edge
          : c.near;
      e.pix.fillRange(y * e.W, (y + 1) * e.W, colour);
    }
    // flat pixel art: some blocks, so that a view's place shows
    for (var j = 0; j < 40; j++) {
      for (var i = 0; i < 32; i++) {
        e.pix[(groundRow - 56 + j) * e.W + 44 + i] = c.edge;
        e.pix[(groundRow - 40 + j) * e.W + 156 + i ~/ 2] = c.near;
      }
    }
    e.zb.fillRange(0, e.zb.length, -1e9);
    e.bakedPix.setAll(0, e.pix);
    e.bakedZ.setAll(0, e.zb);
  }

  @override
  void draw(Ctx c, Map<String, dynamic> W, int a) {
    drawnSpaces.add(W['space'] as String);
    super.draw(c, W, a);
  }

  @override
  void respIcon(Ctx c, String k, num x, num y, num w, num h, int a) {
    cardBoxes.add([x, y, w, h]);
    c.fillStyle = cardColours[k] ?? 0xFF606060;
    c.fillRect(x + 12, y + 12, w - 24, h - 24);
  }
}

/// The fake scene as the screen takes a scene.
StoryScene frame2StoryScene([Frame2Scene? scene]) {
  final s = scene ?? Frame2Scene();
  return StoryScene(
    scene: s,
    frame: SceneFrameSetup(
      engine: ({required still}) =>
          throw StateError('a frame-2 scene has an engine for each space'),
      shadows: (_) => const [],
    ),
    startFrog: frame2Frog,
    spaces: s.spaces,
  );
}
