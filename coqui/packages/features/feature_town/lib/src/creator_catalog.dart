import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/wording.dart';

/// Four viewing directions supported by the Town Character Creator stage.
enum CreatorDirection {
  front('front'),
  right('right'),
  back('back'),
  left('left');

  const CreatorDirection(this.id);

  final String id;

  /// Rotates one quarter-turn counter-clockwise:
  /// `front -> right -> back -> left -> front`.
  CreatorDirection turnLeft() => switch (this) {
    CreatorDirection.front => CreatorDirection.right,
    CreatorDirection.right => CreatorDirection.back,
    CreatorDirection.back => CreatorDirection.left,
    CreatorDirection.left => CreatorDirection.front,
  };

  /// Rotates one quarter-turn clockwise:
  /// `front -> left -> back -> right -> front`.
  CreatorDirection turnRight() => switch (this) {
    CreatorDirection.front => CreatorDirection.left,
    CreatorDirection.left => CreatorDirection.back,
    CreatorDirection.back => CreatorDirection.right,
    CreatorDirection.right => CreatorDirection.front,
  };
}

/// Eight 45-degree viewing directions for 30-degree pitched 3D room characters.
enum CharacterDirection8 {
  front('front', 0.0),
  frontRight('front_right', math.pi / 4),
  right('right', math.pi / 2),
  backRight('back_right', 3 * math.pi / 4),
  back('back', math.pi),
  backLeft('back_left', 5 * math.pi / 4),
  left('left', 3 * math.pi / 2),
  frontLeft('front_left', 7 * math.pi / 4);

  const CharacterDirection8(this.id, this.screenYaw);

  final String id;
  final double screenYaw;

  bool get isRearFacing =>
      this == back || this == backLeft || this == backRight;

  bool get isLeftFacing =>
      this == left || this == backLeft || this == frontLeft;

  CharacterDirection8 get opposite =>
      CharacterDirection8.values[(index + 4) % 8];

  static CharacterDirection8? byId(String id) {
    for (final d in values) {
      if (d.id == id) return d;
    }
    return null;
  }

  static CharacterDirection8 fromCardinal(CreatorDirection d) => switch (d) {
    CreatorDirection.front => front,
    CreatorDirection.right => right,
    CreatorDirection.back => back,
    CreatorDirection.left => left,
  };

  CreatorDirection toCardinal() => switch (this) {
    front || frontRight || frontLeft => CreatorDirection.front,
    right => CreatorDirection.right,
    back || backRight || backLeft => CreatorDirection.back,
    left => CreatorDirection.left,
  };

  /// Computes screen-relative 8-direction heading from world-space facing
  /// [characterFacingYaw] (`atan2(dwy, dwx)` where 0 = +X East, pi/2 = +Y South)
  /// and [cameraCornerYaw] (`TownRoomCorner.yaw`).
  static CharacterDirection8 fromWorldYaw({
    required double characterFacingYaw,
    required double cameraCornerYaw,
  }) {
    final relYaw = (math.pi / 4) - (characterFacingYaw - cameraCornerYaw);
    final octant = (((relYaw / (math.pi / 4)).round()) % 8 + 8) % 8;
    return CharacterDirection8.values[octant];
  }
}

/// Preview animation poses in the Character Creator.
enum CreatorPose {
  idle('idle'),
  walk('walk');

  const CreatorPose(this.id);

  final String id;
}

/// Canonical Character Creator options, defaults, and normalization helpers.
abstract final class CreatorCatalog {
  /// Returns true when [level] uses the A1 kid character stage.
  static bool isKidLevel(CefrLevel level) => level == CefrLevel.a1;

  /// Returns true when [id] is an A1 kid outfit in [kidBodies].
  static bool isKidBodyId(String? id) =>
      id != null && _validKidBodyIds.contains(id);

  /// Returns true when [id] is an A2+ adult outfit in [adultBodies].
  static bool isAdultBodyId(String? id) =>
      id != null && _validAdultBodyIds.contains(id);

  /// Default player appearance for the A1 kid stage and first-time entry.
  static final CharacterAppearance defaultKidAppearance = CharacterAppearance(
    sex: CharacterSex.male,
    bodyId: 'body_child',
    skinToneId: 'skin_tan',
    hairId: 'hair_short_messy',
    hairColorId: 'hair_espresso',
    primaryColorId: 'shirt_teal',
    accentColorId: 'accent_navy',
    gearIds: const [],
  );

  /// Default player appearance for A2+ adult stages.
  static final CharacterAppearance defaultAdultAppearance = CharacterAppearance(
    sex: CharacterSex.male,
    bodyId: 'body_casual_tee',
    skinToneId: 'skin_tan',
    hairId: 'hair_short_messy',
    hairColorId: 'hair_espresso',
    primaryColorId: 'shirt_teal',
    accentColorId: 'accent_navy',
    gearIds: const [],
  );

  /// Default player appearance for first-time Town entry and unknown ID
  /// fallbacks.
  static final CharacterAppearance defaultAppearance = defaultKidAppearance;

  /// Returns the default appearance for [level].
  static CharacterAppearance defaultAppearanceForLevel(CefrLevel level) =>
      isKidLevel(level) ? defaultKidAppearance : defaultAdultAppearance;

  /// Five A1 kid outfits in catalog order.
  static const List<CharacterPartOption> kidBodies = [
    CharacterPartOption(
      id: 'body_child',
      label: TownWording.bodyKidCasual,
      icon: TownIcons.body,
    ),
    CharacterPartOption(
      id: 'body_kid_overalls',
      label: TownWording.bodyKidOveralls,
      icon: TownIcons.body,
    ),
    CharacterPartOption(
      id: 'body_kid_dress',
      label: TownWording.bodyKidDress,
      icon: TownIcons.body,
    ),
    CharacterPartOption(
      id: 'body_kid_hoodie',
      label: TownWording.bodyKidHoodie,
      icon: TownIcons.body,
    ),
    CharacterPartOption(
      id: 'body_toddler',
      label: TownWording.bodyToddler,
      icon: TownIcons.body,
    ),
  ];

  /// Five A2+ adult outfits in board order.
  static const List<CharacterPartOption> adultBodies = [
    CharacterPartOption(
      id: 'body_casual_tee',
      label: TownWording.bodyCasualTee,
      icon: TownIcons.body,
    ),
    CharacterPartOption(
      id: 'body_hoodie',
      label: TownWording.bodyHoodie,
      icon: TownIcons.body,
    ),
    CharacterPartOption(
      id: 'body_casual_skirt',
      label: TownWording.bodyCasualSkirt,
      icon: TownIcons.body,
    ),
    CharacterPartOption(
      id: 'body_work_shirt',
      label: TownWording.bodyWorkShirt,
      icon: TownIcons.body,
    ),
    CharacterPartOption(
      id: 'body_cardigan',
      label: TownWording.bodyCardigan,
      icon: TownIcons.body,
    ),
  ];

  /// All ten kid + adult outfits the player can wear, in catalog order.
  static const List<CharacterPartOption> allBodies = [
    ...kidBodies,
    ...adultBodies,
  ];

  /// All outfits the player can wear (the NPC-only [npcBodyIds] are not here).
  static const List<CharacterPartOption> bodies = allBodies;

  /// Bodies only Town people wear, never the player: the shopkeeper's apron,
  /// the doctor's coat, the suit and the formal dress.
  static const Set<String> npcBodyIds = {
    'body_apron',
    'body_coat_medical',
    'body_formal_suit',
    'body_formal_dress',
  };

  /// Hairstyles only Town people wear, never the player.
  static const Set<String> npcHairIds = {'hair_ponytail'};

  /// Face gear only Town people wear, never the player, in draw order (the
  /// mustache is drawn over the beard).
  static const List<String> npcFaceGearIds = [
    'acc_beard_short',
    'acc_mustache',
  ];

  /// Glasses only Town people wear (the player's are `acc_glasses_round`).
  static const List<String> npcGlassesIds = [
    'acc_glasses_rect',
    'acc_sunglasses',
  ];

  /// Hats only Town people wear (the player's head gear is `acc_cap`).
  static const List<String> npcHatIds = ['acc_sunhat', 'acc_beanie'];

  /// Things held in the right hand, only by Town people.
  static const List<String> npcHandGearIds = ['acc_tote_bag', 'acc_briefcase'];

  /// Every gear id only Town people wear, in the order they are kept.
  static const List<String> npcGearIds = [
    ...npcFaceGearIds,
    ...npcGlassesIds,
    ...npcHatIds,
    ...npcHandGearIds,
  ];

  /// Returns the stage-appropriate outfits for [level].
  static List<CharacterPartOption> bodiesForLevel(CefrLevel level) =>
      isKidLevel(level) ? kidBodies : adultBodies;

  /// Nine hairstyles in board order (board's five first).
  static const List<CharacterPartOption> hairStyles = [
    CharacterPartOption(
      id: 'hair_short_messy',
      label: TownWording.hairShortMessy,
      icon: TownIcons.hairStyle,
    ),
    CharacterPartOption(
      id: 'hair_side_part',
      label: TownWording.hairSidePart,
      icon: TownIcons.hairStyle,
    ),
    CharacterPartOption(
      id: 'hair_fade',
      label: TownWording.hairFade,
      icon: TownIcons.hairStyle,
    ),
    CharacterPartOption(
      id: 'hair_curly_afro',
      label: TownWording.hairCurlyAfro,
      icon: TownIcons.hairStyle,
    ),
    CharacterPartOption(
      id: 'hair_bob',
      label: TownWording.hairBob,
      icon: TownIcons.hairStyle,
    ),
    CharacterPartOption(
      id: 'hair_wavy_mid',
      label: TownWording.hairWavyMid,
      icon: TownIcons.hairStyle,
    ),
    CharacterPartOption(
      id: 'hair_long_straight',
      label: TownWording.hairLongStraight,
      icon: TownIcons.hairStyle,
    ),
    CharacterPartOption(
      id: 'hair_bun',
      label: TownWording.hairBun,
      icon: TownIcons.hairStyle,
    ),
    CharacterPartOption(
      id: 'hair_braids',
      label: TownWording.hairBraids,
      icon: TownIcons.hairStyle,
    ),
  ];

  /// Three starter gear items in board order.
  static final List<CharacterPartOption> gear = [
    CharacterPartOption(
      id: 'acc_glasses_round',
      label: TownWording.gearGlasses,
      icon: TownIcons.glasses,
    ),
    const CharacterPartOption(
      id: 'acc_cap',
      label: TownWording.gearCap,
      icon: TownIcons.cap,
    ),
    CharacterPartOption(
      id: 'acc_backpack',
      label: TownWording.gearBackpack,
      icon: TownIcons.backpack,
    ),
  ];

  static final Set<String> _validKidBodyIds = {for (final b in kidBodies) b.id};
  static final Set<String> _validAdultBodyIds = {
    for (final b in adultBodies) b.id,
  };
  static final Set<String> _validAllBodyIds = {for (final b in allBodies) b.id};
  static final Set<String> _validSkinToneIds = {
    for (final s in TownCharacterSwatches.skinTones) s.id,
  };
  static final Set<String> _validHairIds = {for (final h in hairStyles) h.id};
  static final Set<String> _validHairColorIds = {
    for (final h in TownCharacterSwatches.hairColors) h.id,
  };
  static final Set<String> _validPrimaryColorIds = {
    for (final p in TownCharacterSwatches.primaryColors) p.id,
  };
  static final Set<String> _validAccentColorIds = {
    for (final a in TownCharacterSwatches.accentColors) a.id,
  };
  static final List<String> _gearOrder = [for (final g in gear) g.id];
  static final List<String> _npcGearOrder = [..._gearOrder, ...npcGearIds];

  /// Normalizes [raw] into valid catalog IDs, falling back unknown/legacy IDs
  /// to the stage default (or [defaultAppearance] when [learnerLevel] is
  /// omitted) and sorting/filtering [gearIds] in catalog order.
  ///
  /// The NPC-only ids ([npcBodyIds], [npcHairIds], [npcGearIds]) are valid only when
  /// [learnerLevel] is null, which is how the compositor draws Town people. With
  /// a level they fall back or are dropped like any unknown id (the hair falls
  /// back to the default hair). For the
  /// player's own look without a level use [normalizePlayerAppearance].
  static CharacterAppearance normalizeAppearance(
    CharacterAppearance raw, {
    CefrLevel? learnerLevel,
  }) {
    final rawGear = raw.gearIds.toSet();
    final normalizedGear = [
      for (final id in learnerLevel == null ? _npcGearOrder : _gearOrder)
        if (rawGear.contains(id)) id,
    ];
    final Set<String> validBodyIds;
    final String fallbackBodyId;
    if (learnerLevel != null) {
      final isKid = isKidLevel(learnerLevel);
      validBodyIds = isKid ? _validKidBodyIds : _validAdultBodyIds;
      fallbackBodyId = defaultAppearanceForLevel(learnerLevel).bodyId;
    } else {
      validBodyIds = {..._validAllBodyIds, ...npcBodyIds};
      fallbackBodyId = defaultAppearance.bodyId;
    }
    return CharacterAppearance(
      sex: raw.sex,
      bodyId: validBodyIds.contains(raw.bodyId) ? raw.bodyId : fallbackBodyId,
      skinToneId: _validSkinToneIds.contains(raw.skinToneId)
          ? raw.skinToneId
          : defaultAppearance.skinToneId,
      hairId:
          _validHairIds.contains(raw.hairId) ||
              (learnerLevel == null && npcHairIds.contains(raw.hairId))
          ? raw.hairId
          : defaultAppearance.hairId,
      hairColorId: _validHairColorIds.contains(raw.hairColorId)
          ? raw.hairColorId
          : defaultAppearance.hairColorId,
      primaryColorId: _validPrimaryColorIds.contains(raw.primaryColorId)
          ? raw.primaryColorId
          : defaultAppearance.primaryColorId,
      accentColorId: _validAccentColorIds.contains(raw.accentColorId)
          ? raw.accentColorId
          : defaultAppearance.accentColorId,
      gearIds: normalizedGear,
    );
  }

  /// Normalizes the player's own [raw] look when no level is known (a saved
  /// game, the room): like [normalizeAppearance] without a level, but every
  /// NPC-only piece goes. The body falls back to the adult default, the hair
  /// to the default hair, and the NPC-only gear is dropped.
  static CharacterAppearance normalizePlayerAppearance(
    CharacterAppearance raw,
  ) {
    final normalized = normalizeAppearance(raw);
    final npcGear = npcGearIds.toSet();
    return normalized.copyWith(
      bodyId: npcBodyIds.contains(normalized.bodyId)
          ? defaultAdultAppearance.bodyId
          : normalized.bodyId,
      hairId: npcHairIds.contains(normalized.hairId)
          ? defaultAppearance.hairId
          : normalized.hairId,
      gearIds: [
        for (final id in normalized.gearIds)
          if (!npcGear.contains(id)) id,
      ],
    );
  }

  /// Transitions an A1 kid [kidAppearance] into the corresponding A2+ adult
  /// outfit while preserving sex, skin tone, hair, colors, and compatible gear.
  static CharacterAppearance transitionKidToAdultAppearance(
    CharacterAppearance kidAppearance,
  ) {
    final mappedBodyId = switch (kidAppearance.bodyId) {
      'body_child' => 'body_casual_tee',
      'body_kid_hoodie' => 'body_hoodie',
      'body_kid_dress' => 'body_casual_skirt',
      'body_kid_overalls' => 'body_work_shirt',
      'body_toddler' => 'body_casual_tee',
      _ =>
        _validAdultBodyIds.contains(kidAppearance.bodyId)
            ? kidAppearance.bodyId
            : 'body_casual_tee',
    };
    return normalizeAppearance(
      kidAppearance.copyWith(bodyId: mappedBodyId),
      learnerLevel: CefrLevel.a2,
    );
  }
}
