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

/// Preview animation poses in the Character Creator.
enum CreatorPose {
  idle('idle'),
  walk('walk');

  const CreatorPose(this.id);

  final String id;
}

/// Canonical Character Creator options, defaults, and normalization helpers.
abstract final class CreatorCatalog {
  /// Default player appearance for first-time Town entry and unknown ID
  /// fallbacks.
  static final CharacterAppearance defaultAppearance = CharacterAppearance(
    bodyId: 'body_casual_tee',
    skinToneId: 'skin_tan',
    hairId: 'hair_short_messy',
    hairColorId: 'hair_espresso',
    accentColorId: 'accent_navy',
    gearIds: const [],
  );

  /// Five starter outfits in board order.
  static const List<CharacterPartOption> bodies = [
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

  /// Ten hairstyles in board order (board's five first).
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
      id: 'hair_ponytail',
      label: TownWording.hairPonytail,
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

  static final Set<String> _validBodyIds = {for (final b in bodies) b.id};
  static final Set<String> _validSkinToneIds = {
    for (final s in TownCharacterSwatches.skinTones) s.id,
  };
  static final Set<String> _validHairIds = {for (final h in hairStyles) h.id};
  static final Set<String> _validHairColorIds = {
    for (final h in TownCharacterSwatches.hairColors) h.id,
  };
  static final Set<String> _validAccentColorIds = {
    for (final a in TownCharacterSwatches.accentColors) a.id,
  };
  static final List<String> _gearOrder = [for (final g in gear) g.id];

  /// Normalizes [raw] into valid catalog IDs, falling back unknown/legacy IDs
  /// to [defaultAppearance] and sorting/filtering [gearIds] in catalog order.
  static CharacterAppearance normalizeAppearance(CharacterAppearance raw) {
    final rawGear = raw.gearIds.toSet();
    final normalizedGear = [
      for (final id in _gearOrder)
        if (rawGear.contains(id)) id,
    ];
    return CharacterAppearance(
      bodyId: _validBodyIds.contains(raw.bodyId)
          ? raw.bodyId
          : defaultAppearance.bodyId,
      skinToneId: _validSkinToneIds.contains(raw.skinToneId)
          ? raw.skinToneId
          : defaultAppearance.skinToneId,
      hairId: _validHairIds.contains(raw.hairId)
          ? raw.hairId
          : defaultAppearance.hairId,
      hairColorId: _validHairColorIds.contains(raw.hairColorId)
          ? raw.hairColorId
          : defaultAppearance.hairColorId,
      accentColorId: _validAccentColorIds.contains(raw.accentColorId)
          ? raw.accentColorId
          : defaultAppearance.accentColorId,
      gearIds: normalizedGear,
    );
  }
}
