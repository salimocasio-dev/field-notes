import 'package:coqui_contracts/coqui_contracts.dart';

/// In-memory [TownPack] fixture for tests and local Town development.
///
/// What it does: supplies a coherent two-room Spanish Town fixture (`home` and
/// `colmado`) with 10 vocabulary items matching the room touch areas 1-to-1,
/// one NPC (`don_rafa`), three dialogue rules, count/digit words `1`..`5`,
/// and sign strings. Every constructor field is optional so tests can override
/// any part of the pack while keeping the rest intact, and all exposed
/// collections are unmodifiable.
///
/// What it does not do: no asset loading, no JSON parsing from disk, and no
/// full multi-building A1-B2 town catalog.
class FakeTownPack implements TownPack {
  /// Default player appearance used across Town test fixtures.
  static final CharacterAppearance defaultPlayerAppearance =
      CharacterAppearance(
        bodyId: 'body_adult_a',
        skinToneId: 'tone_3',
        hairId: 'hair_short',
        hairColorId: 'dark_brown',
        accentColorId: 'teal',
      );

  /// Default colmado clerk appearance for Don Rafa.
  static final CharacterAppearance defaultClerkAppearance = CharacterAppearance(
    bodyId: 'body_adult_b',
    skinToneId: 'tone_4',
    hairId: 'hair_waves',
    hairColorId: 'gray',
    accentColorId: 'amber',
    gearIds: ['apron'],
  );

  FakeTownPack({
    Language? language,
    TownLayout? layout,
    Map<String, TownItem>? items,
    Map<String, TownRoomLayout>? rooms,
    Map<String, TownNpc>? npcs,
    List<TownDialogueRule>? dialogueRules,
    Map<int, Map<String, String>>? countWords,
    Map<String, String>? digitWords,
    Map<String, String>? signs,
  }) : language = language ?? Language.spanish,
       layout = layout ?? _defaultLayout(),
       items = Map.unmodifiable(items ?? _defaultItems()),
       rooms = Map.unmodifiable(rooms ?? _defaultRooms()),
       npcs = Map.unmodifiable(npcs ?? _defaultNpcs()),
       dialogueRules = List.unmodifiable(
         dialogueRules ?? _defaultDialogueRules(),
       ),
       countWords = Map.unmodifiable({
         for (final entry in (countWords ?? _defaultCountWords()).entries)
           entry.key: Map<String, String>.unmodifiable(entry.value),
       }),
       digitWords = Map.unmodifiable(digitWords ?? _defaultDigitWords()),
       signs = Map.unmodifiable(signs ?? _defaultSigns());

  @override
  final Language language;

  @override
  final TownLayout layout;

  @override
  final Map<String, TownItem> items;

  @override
  final Map<String, TownRoomLayout> rooms;

  @override
  final Map<String, TownNpc> npcs;

  @override
  final List<TownDialogueRule> dialogueRules;

  @override
  final Map<int, Map<String, String>> countWords;

  @override
  final Map<String, String> digitWords;

  @override
  final Map<String, String> signs;

  static TownLayout _defaultLayout() => TownLayout(
    nodes: const [
      TownNode(id: 'node_home', x: 40, y: 120),
      TownNode(id: 'node_colmado', x: 180, y: 120),
    ],
    streets: [
      TownStreet(
        id: 'street_principal',
        fromNodeId: 'node_home',
        toNodeId: 'node_colmado',
        waypoints: const [(x: 110.0, y: 120.0)],
      ),
    ],
    buildings: [
      TownBuilding(
        id: 'home',
        nodeId: 'node_home',
        lockedUntilLevel: CefrLevel.a1,
        unlockWords: const [],
        entryRoomId: 'home_room',
        primaryArea: NeedArea.tired,
      ),
      TownBuilding(
        id: 'colmado',
        nodeId: 'node_colmado',
        lockedUntilLevel: CefrLevel.a1,
        unlockWords: const [],
        entryRoomId: 'colmado_interior',
        primaryArea: NeedArea.hungry,
      ),
    ],
  );

  static Map<String, TownRoomLayout> _defaultRooms() => {
    'home_room': TownRoomLayout(
      id: 'home_room',
      buildingId: 'home',
      level: CefrLevel.a1,
      sizeW: 216,
      sizeH: 384,
      spots: const {
        'spawn': (x: 108.0, y: 260.0),
        'bed': (x: 48.0, y: 210.0),
        'table': (x: 150.0, y: 240.0),
        'door': (x: 108.0, y: 340.0),
      },
      touchAreas: const [
        TownTouchArea(
          id: 'home_bed',
          itemId: 'cama',
          x: 24,
          y: 190,
          w: 56,
          h: 48,
        ),
        TownTouchArea(
          id: 'home_table',
          itemId: 'mesa',
          x: 132,
          y: 220,
          w: 48,
          h: 36,
        ),
        TownTouchArea(
          id: 'home_lamp',
          itemId: 'lampara',
          x: 140,
          y: 184,
          w: 24,
          h: 32,
        ),
        TownTouchArea(
          id: 'home_bills',
          itemId: 'cuenta',
          x: 154,
          y: 226,
          w: 20,
          h: 16,
        ),
      ],
      signAnchors: const [
        TownSignAnchor(
          id: 'home_sign',
          textKey: 'sign_home',
          x: 64,
          y: 36,
          w: 88,
          h: 20,
        ),
      ],
      walkablePolygon: const [
        (x: 24.0, y: 210.0),
        (x: 192.0, y: 210.0),
        (x: 192.0, y: 350.0),
        (x: 24.0, y: 350.0),
      ],
      dynamicOverlays: const [
        TownOverlaySpec(
          id: 'home_lamp_light',
          kind: 'light',
          stateFlag: 'home_lamp_on',
          x: 140,
          y: 184,
        ),
        TownOverlaySpec(
          id: 'home_door_open',
          kind: 'door',
          stateFlag: 'home_door_open',
          x: 96,
          y: 328,
        ),
      ],
    ),
    'colmado_interior': TownRoomLayout(
      id: 'colmado_interior',
      buildingId: 'colmado',
      level: CefrLevel.a1,
      sizeW: 216,
      sizeH: 384,
      spots: const {
        'spawn': (x: 108.0, y: 320.0),
        'counter': (x: 108.0, y: 210.0),
        'clerk': (x: 108.0, y: 168.0),
        'door': (x: 108.0, y: 356.0),
      },
      touchAreas: const [
        TownTouchArea(
          id: 'colmado_pan',
          itemId: 'pan',
          x: 36,
          y: 180,
          w: 32,
          h: 24,
        ),
        TownTouchArea(
          id: 'colmado_agua',
          itemId: 'agua',
          x: 76,
          y: 180,
          w: 32,
          h: 24,
        ),
        TownTouchArea(
          id: 'colmado_pollo',
          itemId: 'pollo',
          x: 116,
          y: 180,
          w: 32,
          h: 24,
        ),
        TownTouchArea(
          id: 'colmado_bollo',
          itemId: 'bollo',
          x: 156,
          y: 180,
          w: 32,
          h: 24,
        ),
        TownTouchArea(
          id: 'colmado_cafe',
          itemId: 'cafe',
          x: 48,
          y: 224,
          w: 28,
          h: 24,
        ),
        TownTouchArea(
          id: 'colmado_sopa',
          itemId: 'sopa',
          x: 144,
          y: 224,
          w: 28,
          h: 24,
        ),
      ],
      signAnchors: const [
        TownSignAnchor(
          id: 'colmado_sign',
          textKey: 'sign_colmado',
          x: 44,
          y: 28,
          w: 128,
          h: 22,
        ),
      ],
      walkablePolygon: const [
        (x: 20.0, y: 220.0),
        (x: 196.0, y: 220.0),
        (x: 196.0, y: 360.0),
        (x: 20.0, y: 360.0),
      ],
      dynamicOverlays: const [
        TownOverlaySpec(
          id: 'colmado_open_light',
          kind: 'light',
          stateFlag: 'colmado_open',
          x: 164,
          y: 40,
        ),
        TownOverlaySpec(
          id: 'colmado_door_open',
          kind: 'door',
          stateFlag: 'colmado_door_open',
          x: 96,
          y: 344,
        ),
      ],
    ),
  };

  static Map<String, TownItem> _defaultItems() => {
    'pan': TownItem(
      id: 'pan',
      lemma: 'pan',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.hungry,
      forms: const {
        'singular': 'pan',
        'plural': 'panes',
        'gender': 'm',
        'article': 'el',
      },
      tags: const {'food', 'colmado'},
      isCore: true,
    ),
    'agua': TownItem(
      id: 'agua',
      lemma: 'agua',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.hungry,
      forms: const {
        'singular': 'agua',
        'plural': 'aguas',
        'gender': 'f',
        'article': 'el',
      },
      tags: const {'drink', 'colmado'},
      isCore: true,
    ),
    'pollo': TownItem(
      id: 'pollo',
      lemma: 'pollo',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.hungry,
      forms: const {
        'singular': 'pollo',
        'plural': 'pollos',
        'gender': 'm',
        'article': 'el',
      },
      tags: const {'food', 'colmado'},
      isCore: true,
    ),
    'bollo': TownItem(
      id: 'bollo',
      lemma: 'bollo',
      kind: ItemKind.word,
      level: CefrLevel.a2,
      area: NeedArea.hungry,
      forms: const {
        'singular': 'bollo',
        'plural': 'bollos',
        'gender': 'm',
        'article': 'el',
      },
      tags: const {'food', 'colmado'},
      isCore: true,
    ),
    'cafe': TownItem(
      id: 'cafe',
      lemma: 'café',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.hungry,
      forms: const {
        'singular': 'café',
        'plural': 'cafés',
        'gender': 'm',
        'article': 'el',
      },
      tags: const {'drink', 'colmado'},
      isCore: true,
    ),
    'sopa': TownItem(
      id: 'sopa',
      lemma: 'sopa',
      kind: ItemKind.word,
      level: CefrLevel.a2,
      area: NeedArea.hungry,
      forms: const {
        'singular': 'sopa',
        'plural': 'sopas',
        'gender': 'f',
        'article': 'la',
      },
      tags: const {'food', 'colmado'},
      isCore: true,
    ),
    'cama': TownItem(
      id: 'cama',
      lemma: 'cama',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.tired,
      forms: const {
        'singular': 'cama',
        'plural': 'camas',
        'gender': 'f',
        'article': 'la',
      },
      tags: const {'furniture', 'home'},
      isCore: true,
    ),
    'mesa': TownItem(
      id: 'mesa',
      lemma: 'mesa',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.messyHome,
      forms: const {
        'singular': 'mesa',
        'plural': 'mesas',
        'gender': 'f',
        'article': 'la',
      },
      tags: const {'furniture', 'home'},
      isCore: true,
    ),
    'lampara': TownItem(
      id: 'lampara',
      lemma: 'lámpara',
      kind: ItemKind.word,
      level: CefrLevel.a2,
      speakingTier: SpeakingTier.receptiveFirst,
      area: NeedArea.messyHome,
      forms: const {
        'singular': 'lámpara',
        'plural': 'lámparas',
        'gender': 'f',
        'article': 'la',
      },
      tags: const {'furniture', 'home'},
      isCore: false,
    ),
    'cuenta': TownItem(
      id: 'cuenta',
      lemma: 'cuenta',
      kind: ItemKind.word,
      level: CefrLevel.a2,
      area: NeedArea.bills,
      forms: const {
        'singular': 'cuenta',
        'plural': 'cuentas',
        'gender': 'f',
        'article': 'la',
      },
      synonyms: const ['factura'],
      tags: const {'bills', 'home'},
      isCore: true,
    ),
  };

  static Map<String, TownNpc> _defaultNpcs() => {
    'don_rafa': TownNpc(
      id: 'don_rafa',
      name: 'Don Rafa',
      role: 'clerk',
      level: CefrLevel.a1,
      homeBuildingId: 'colmado',
      appearance: defaultClerkAppearance,
      voiceId: 'fake_don_rafa',
      tags: const {'shopkeeper', 'colmado'},
    ),
  };

  static List<TownDialogueRule> _defaultDialogueRules() => [
    TownDialogueRule(
      id: 'colmado_greet',
      criteria: const {'building': 'colmado', 'speaker': 'don_rafa'},
      template: '¡Buenos días! ¿Qué te pongo hoy?',
      clipId: 'fake_colmado_greet',
      cooldownTicks: 2,
    ),
    TownDialogueRule(
      id: 'colmado_ask_item',
      criteria: const {
        'building': 'colmado',
        'speaker': 'don_rafa',
        'event': 'prompt',
      },
      template: '¿Quieres {item}?',
      clipId: 'fake_colmado_ask',
      cooldownTicks: 1,
      dueWordSlot: 'item',
    ),
    TownDialogueRule(
      id: 'colmado_pardon',
      criteria: const {'speaker': 'don_rafa', 'event': 'unrecognized'},
      template: '¿Perdón? ¿Me lo repites?',
      clipId: 'fake_colmado_pardon',
      cooldownTicks: 0,
    ),
  ];

  static Map<int, Map<String, String>> _defaultCountWords() => const {
    1: {'m': 'un', 'f': 'una', 'default': 'uno'},
    2: {'default': 'dos'},
    3: {'default': 'tres'},
    4: {'default': 'cuatro'},
    5: {'default': 'cinco'},
  };

  static Map<String, String> _defaultDigitWords() => const {
    '1': 'uno',
    '2': 'dos',
    '3': 'tres',
    '4': 'cuatro',
    '5': 'cinco',
  };

  static Map<String, String> _defaultSigns() => const {
    'sign_home': 'Casa',
    'sign_colmado': 'El colmado',
  };
}
