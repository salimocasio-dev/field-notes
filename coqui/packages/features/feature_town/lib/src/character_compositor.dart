import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/character_face_styling.dart';
import 'package:feature_town/src/character_smooth_compositor.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:material_ui/material_ui.dart' show Color;

/// Pure-Dart layered sprite compositor producing `0xAABBGGRR` pixels
/// supporting both v2 smooth RGBA+mask packs and legacy v1 palette-indexed packs.
abstract final class CharacterCompositor {
  static const int _skinSlotStart = 2;
  static const int _hairSlotStart = 6;
  static const int _primarySlotStart = 10;
  static const int _accentSlotStart = 14;
  static const int _opaqueAlpha = 0xFF000000;

  /// Destination Y coordinate below which lower hanging hair may remain
  /// visible when `acc_cap` is equipped; all upper crown hair (`py < Y`)
  /// is clipped so hair never pokes through or alongside the cap.
  @visibleForTesting
  static int capCrownClipY(
    CreatorSpriteCell bodyFrame, {
    int cellHeight = 64,
  }) =>
      (bodyFrame.headY -
              2.0 * (cellHeight / 64.0) +
              0.25 * math.max(1.0, bodyFrame.headRadiusPx))
          .ceil();

  /// Builds a 4-shade `0xAABBGGRR` ramp matching `TownPalettes.rampFromBaseRgb`
  /// from a `TownCharacterSwatches` [color].
  static Uint32List rampFromColor(Color color) {
    final r = (color.r * 255).round().clamp(0, 255);
    final g = (color.g * 255).round().clamp(0, 255);
    final b = (color.b * 255).round().clamp(0, 255);

    int scaleR(double f, [int bias = 0]) =>
        (r * f + bias).round().clamp(0, 255);
    int scaleG(double f, [int bias = 0]) =>
        (g * f + bias).round().clamp(0, 255);
    int scaleB(double f, [int bias = 0]) =>
        (b * f + bias).round().clamp(0, 255);

    int pack(int rr, int gg, int bb) =>
        _opaqueAlpha | (bb << 16) | (gg << 8) | rr;

    return Uint32List.fromList([
      pack(scaleR(0.56), scaleG(0.52), scaleB(0.58)),
      pack(scaleR(0.76), scaleG(0.73), scaleB(0.77)),
      pack(r, g, b),
      pack(scaleR(1.08, 12), scaleG(1.08, 12), scaleB(1.06, 10)),
    ]);
  }

  /// Creates a palette copy with any provided 4-shade ramps applied into
  /// slots `[2..5]` (skin), `[6..9]` (hair), `[10..13]` (primary), and
  /// `[14..17]` (accent).
  static Uint32List swapPalette(
    Uint32List basePalette, {
    Uint32List? skinRamp,
    Uint32List? hairRamp,
    Uint32List? primaryRamp,
    Uint32List? accentRamp,
  }) {
    final out = Uint32List.fromList(basePalette);
    if (skinRamp != null) _writeRamp(out, _skinSlotStart, skinRamp);
    if (hairRamp != null) _writeRamp(out, _hairSlotStart, hairRamp);
    if (primaryRamp != null) _writeRamp(out, _primarySlotStart, primaryRamp);
    if (accentRamp != null) _writeRamp(out, _accentSlotStart, accentRamp);
    return out;
  }

  static void _writeRamp(Uint32List palette, int start, Uint32List ramp) {
    for (var i = 0; i < 4 && start + i < palette.length; i++) {
      palette[start + i] = ramp[i];
    }
  }

  static Color _colorForId(String id, List<CharacterSwatchOption> group) {
    for (final option in group) {
      if (option.id == id) return option.color;
    }
    return group.first.color;
  }

  /// Resolves the active [CreatorSpriteCell] body frame for 4-way composition.
  static CreatorSpriteCell? resolveBodyFrame({
    required CreatorSpritePack pack,
    required CharacterAppearance rawAppearance,
    required CreatorDirection direction,
    required CreatorPose pose,
    required int frameIndex,
  }) {
    if (pack.bodies.isEmpty) return null;
    final appearance = CreatorCatalog.normalizeAppearance(rawAppearance);
    final bodyAsset =
        pack.bodies[appearance.bodyId] ?? pack.bodies.values.first;
    final frames = bodyAsset.framesFor(pose, direction);
    if (frames.isEmpty) return null;
    return frames[frameIndex % frames.length];
  }

  /// Resolves the active [CreatorSpriteCell] body frame for 8-way composition.
  static CreatorSpriteCell? resolveBodyFrame8({
    required CreatorSpritePack pack,
    required CharacterAppearance rawAppearance,
    required CharacterDirection8 direction,
    required CreatorPose pose,
    required int frameIndex,
  }) {
    if (pack.bodies.isEmpty) return null;
    final appearance = CreatorCatalog.normalizeAppearance(rawAppearance);
    final bodyAsset =
        pack.bodies[appearance.bodyId] ?? pack.bodies.values.first;
    final frames = bodyAsset.framesFor8(pose, direction);
    if (frames.isEmpty) return null;
    return frames[frameIndex % frames.length];
  }

  /// Composites [rawAppearance] at [direction], [pose], and [frameIndex] from
  /// [pack] into [out] (if supplied, must have length `cellWidth * cellHeight`),
  /// returning the resulting `0xAABBGGRR` pixel buffer.
  static Uint32List compose({
    required CreatorSpritePack pack,
    required CharacterAppearance rawAppearance,
    required CreatorDirection direction,
    required CreatorPose pose,
    required int frameIndex,
    Uint32List? out,
  }) {
    final w = pack.cellWidth;
    final h = pack.cellHeight;
    final pixelCount = w * h;
    if (out != null && out.length < pixelCount) {
      throw RangeError.value(
        out.length,
        'out.length',
        'Expected at least $pixelCount pixels',
      );
    }
    final dst = out ?? Uint32List(pixelCount);
    dst.fillRange(0, pixelCount, 0);

    if (pack.bodies.isEmpty) return dst;
    final appearance = CreatorCatalog.normalizeAppearance(rawAppearance);
    final bodyAsset =
        pack.bodies[appearance.bodyId] ?? pack.bodies.values.first;
    final frames = bodyAsset.framesFor(pose, direction);
    if (frames.isEmpty) return dst;
    final bodyFrame = frames[frameIndex % frames.length];

    final skinColor = _colorForId(
      appearance.skinToneId,
      TownCharacterSwatches.skinTones,
    );
    final hairColor = _colorForId(
      appearance.hairColorId,
      TownCharacterSwatches.hairColors,
    );
    final primaryColor = _colorForId(
      appearance.primaryColorId,
      TownCharacterSwatches.primaryColors,
    );
    final accentColor = _colorForId(
      appearance.accentColorId,
      TownCharacterSwatches.accentColors,
    );

    final skinRamp = rampFromColor(skinColor);
    final hairRamp = rampFromColor(hairColor);
    final primaryRamp = rampFromColor(primaryColor);
    final accentRamp = rampFromColor(accentColor);

    final skinRgb = smoothRgbFromColor(skinColor);
    final hairRgb = smoothRgbFromColor(hairColor);
    final primaryRgb = smoothRgbFromColor(primaryColor);
    final accentRgb = smoothRgbFromColor(accentColor);

    final bodyPalette = pack.isSmooth
        ? Uint32List(0)
        : swapPalette(
            bodyAsset.palette,
            skinRamp: skinRamp,
            hairRamp: hairRamp,
            primaryRamp: primaryRamp,
            accentRamp: accentRamp,
          );

    final hairAsset = pack.hairs[appearance.hairId];
    final hairDir = hairAsset?.forDirection(direction);
    final hairPalette = (hairAsset == null || pack.isSmooth)
        ? null
        : swapPalette(hairAsset.palette, hairRamp: hairRamp);

    final hasBackpack = appearance.gearIds.contains('acc_backpack');
    final worn = <CreatorGearAsset>[
      for (final id in appearance.gearIds)
        if (pack.gears[id] != null) pack.gears[id]!,
    ];
    List<CreatorGearAsset> byMount(
      CreatorGearMount mount, {
      bool Function(CreatorGearAsset)? where,
    }) => [
      for (final g in worn)
        if (g.mount == mount && (where?.call(g) ?? true)) g,
    ];
    final faceGear = byMount(CreatorGearMount.face);
    final glasses = byMount(
      CreatorGearMount.head,
      where: (g) => g.id != _capId,
    );
    final hats = [
      ...byMount(CreatorGearMount.hat),
      ...byMount(CreatorGearMount.head, where: (g) => g.id == _capId),
    ];
    final handGear = byMount(CreatorGearMount.hand);
    final dir8 = CharacterDirection8.fromCardinal(direction);
    final face = faceMetricsForCell(
      bodyFrame,
      bodyAsset.palette,
      w,
      h,
      direction: dir8,
    );
    final hairMinDstY = hats.isNotEmpty
        ? (pack.isAngled
              ? (face.headTopY + 0.50 * (face.eyeY - face.headTopY)).round()
              : capCrownClipY(bodyFrame, cellHeight: h))
        : 0;
    final hairDyOffset = !pack.isAngled
        ? -1.0
        : _angledHairDyOffset(appearance.hairId, bodyFrame.headRadiusPx);

    // 1. Backpack and hand gear behind the body.
    if (hasBackpack && direction != CreatorDirection.back) {
      _compositeBackpack(
        dst: dst,
        w: w,
        h: h,
        pack: pack,
        bodyFrame: bodyFrame,
        viewDirection: direction,
        accentRamp: accentRamp,
        accentRgb: accentRgb,
      );
    }
    if (direction == CreatorDirection.left) {
      _compositeHandGear(
        dst,
        w,
        h,
        handGear,
        bodyFrame,
        direction,
        accentRamp,
        accentRgb,
      );
    }

    // 2. Hair back layer behind body.
    if (hairDir != null) {
      _compositeHairLayer(
        dst: dst,
        w: w,
        h: h,
        bodyFrame: bodyFrame,
        hairDir: hairDir,
        isBack: true,
        hairPalette: hairPalette,
        hairRgb: hairRgb,
        dyOffset: hairDyOffset,
        minDstY: hairMinDstY,
      );
    }

    // 3. Body layer.
    _blitBodyCell(
      dst: dst,
      pixelCount: pixelCount,
      cell: bodyFrame,
      bodyPalette: bodyPalette,
      skinRgb: skinRgb,
      hairRgb: hairRgb,
      primaryRgb: primaryRgb,
      accentRgb: accentRgb,
      splitOverallsDenim: appearance.bodyId == 'body_kid_overalls',
    );
    cleanShoeWhiteHalo(
      dst,
      bodyFrame.indices,
      bodyAsset.palette,
      bodyPalette,
      w,
      h,
      bodyCell: bodyFrame,
    );
    applySexAppearance(
      dst: dst,
      headIndices: bodyFrame.indices,
      torsoIndices: bodyFrame.indices,
      w: w,
      h: h,
      sex: appearance.sex,
      bodyId: appearance.bodyId,
      isRear: direction == CreatorDirection.back,
      isFrontOrThreeQuarter: direction == CreatorDirection.front,
      isProfileLeft: direction == CreatorDirection.left,
      isProfileRight: direction == CreatorDirection.right,
      face: face,
      skinRamp: skinRamp,
      hairRamp: hairRamp,
      bodyPalette: bodyPalette,
      headX: bodyFrame.headX,
      headRadiusPx: bodyFrame.headRadiusPx,
      headCell: bodyFrame,
      torsoCell: bodyFrame,
    );

    // 4. Backpack in front of body when facing away.
    if (hasBackpack && direction == CreatorDirection.back) {
      _compositeBackpack(
        dst: dst,
        w: w,
        h: h,
        pack: pack,
        bodyFrame: bodyFrame,
        viewDirection: direction,
        accentRamp: accentRamp,
        accentRgb: accentRgb,
      );
    }

    // 5. Hair front layer over body.
    if (hairDir != null) {
      _compositeHairLayer(
        dst: dst,
        w: w,
        h: h,
        bodyFrame: bodyFrame,
        hairDir: hairDir,
        isBack: false,
        hairPalette: hairPalette,
        hairRgb: hairRgb,
        dyOffset: hairDyOffset,
        minDstY: hairMinDstY,
      );
    }

    // 6. Face gear in the hair colour, hidden when facing away.
    if (direction != CreatorDirection.back) {
      for (final g in faceGear) {
        _compositeGearOnHead(
          dst,
          w,
          h,
          g,
          bodyFrame,
          direction,
          palette: pack.isSmooth
              ? Uint32List(0)
              : swapPalette(g.palette, hairRamp: hairRamp),
          hairRgb: hairRgb,
        );
      }
    }

    // 7. Hats and the cap on top, in the accent colour.
    final capVisorBottomY = hats.isNotEmpty
        ? _capVisorBottomLimitY(face, bodyFrame, isAngled: pack.isAngled)
        : 0;
    final hatDyOffset = pack.isAngled ? -0.35 * bodyFrame.headRadiusPx : 0.0;
    for (final g in hats) {
      if (g.id == _capId) {
        _compositeCap(
          dst: dst,
          w: w,
          h: h,
          gear: g,
          bodyFrame: bodyFrame,
          direction: dir8,
          face: face,
          accentRamp: accentRamp,
          accentRgb: accentRgb,
          visorLimitY: capVisorBottomY.toDouble(),
          isAngled: pack.isAngled,
        );
      } else {
        _compositeGearOnHead(
          dst,
          w,
          h,
          g,
          bodyFrame,
          direction,
          palette: pack.isSmooth
              ? Uint32List(0)
              : swapPalette(g.palette, accentRamp: accentRamp),
          accentRgb: accentRgb,
          dyOffset: hatDyOffset,
        );
      }
    }

    // 8. Glasses after hats/cap so they never vanish under a cap, hidden from behind.
    if (direction != CreatorDirection.back) {
      _compositeGlasses(
        dst: dst,
        w: w,
        h: h,
        glasses: glasses,
        bodyFrame: bodyFrame,
        direction: dir8,
        face: face,
        minDstY: capVisorBottomY,
        isAngled: pack.isAngled,
      );
    }

    // 9. Hand gear in front of the body in every view but the left.
    if (direction != CreatorDirection.left) {
      _compositeHandGear(
        dst,
        w,
        h,
        handGear,
        bodyFrame,
        direction,
        accentRamp,
        accentRgb,
      );
    }

    return dst;
  }

  /// Composites [rawAppearance] at 8-way [direction], [pose], and [frameIndex]
  /// from [pack] into [out].
  static Uint32List compose8({
    required CreatorSpritePack pack,
    required CharacterAppearance rawAppearance,
    required CharacterDirection8 direction,
    CharacterDirection8? stance,
    required CreatorPose pose,
    required int frameIndex,
    Uint32List? out,
  }) {
    final w = pack.cellWidth;
    final h = pack.cellHeight;
    final pixelCount = w * h;
    if (out != null && out.length < pixelCount) {
      throw RangeError.value(
        out.length,
        'out.length',
        'Expected at least $pixelCount pixels',
      );
    }
    final dst = out ?? Uint32List(pixelCount);
    dst.fillRange(0, pixelCount, 0);

    if (pack.bodies.isEmpty) return dst;
    final appearance = CreatorCatalog.normalizeAppearance(rawAppearance);
    final bodyAsset =
        pack.bodies[appearance.bodyId] ?? pack.bodies.values.first;
    final frames = bodyAsset.framesFor8(pose, direction);
    if (frames.isEmpty) return dst;
    final bodyFrame = frames[frameIndex % frames.length];

    final skinColor = _colorForId(
      appearance.skinToneId,
      TownCharacterSwatches.skinTones,
    );
    final hairColor = _colorForId(
      appearance.hairColorId,
      TownCharacterSwatches.hairColors,
    );
    final primaryColor = _colorForId(
      appearance.primaryColorId,
      TownCharacterSwatches.primaryColors,
    );
    final accentColor = _colorForId(
      appearance.accentColorId,
      TownCharacterSwatches.accentColors,
    );

    final skinRamp = rampFromColor(skinColor);
    final hairRamp = rampFromColor(hairColor);
    final primaryRamp = rampFromColor(primaryColor);
    final accentRamp = rampFromColor(accentColor);

    final skinRgb = smoothRgbFromColor(skinColor);
    final hairRgb = smoothRgbFromColor(hairColor);
    final primaryRgb = smoothRgbFromColor(primaryColor);
    final accentRgb = smoothRgbFromColor(accentColor);

    final isAngled = pack.isAngled;
    final bodyPalette = pack.isSmooth
        ? Uint32List(0)
        : swapPalette(
            bodyAsset.palette,
            skinRamp: skinRamp,
            hairRamp: hairRamp,
            primaryRamp: primaryRamp,
            accentRamp: accentRamp,
          );
    if (!pack.isSmooth &&
        isAngled &&
        appearance.bodyId == 'body_kid_overalls') {
      bodyPalette[10] = accentRamp[1];
      bodyPalette[11] = accentRamp[2];
      bodyPalette[12] = primaryRamp[2];
      bodyPalette[13] = primaryRamp[3];
    }

    final hairAsset = pack.hairs[appearance.hairId];
    final hairDir = hairAsset?.forDirection8(direction);
    final hairPalette = (hairAsset == null || pack.isSmooth)
        ? null
        : swapPalette(hairAsset.palette, hairRamp: hairRamp);

    final hasBackpack = appearance.gearIds.contains('acc_backpack');
    final worn = <CreatorGearAsset>[
      for (final id in appearance.gearIds)
        if (pack.gears[id] != null) pack.gears[id]!,
    ];
    List<CreatorGearAsset> byMount(
      CreatorGearMount mount, {
      bool Function(CreatorGearAsset)? where,
    }) => [
      for (final g in worn)
        if (g.mount == mount && (where?.call(g) ?? true)) g,
    ];
    final faceGear = byMount(CreatorGearMount.face);
    final glasses = byMount(
      CreatorGearMount.head,
      where: (g) => g.id != _capId,
    );
    final hats = [
      ...byMount(CreatorGearMount.hat),
      ...byMount(CreatorGearMount.head, where: (g) => g.id == _capId),
    ];
    final handGear = byMount(CreatorGearMount.hand);

    final face = faceMetricsForCell(
      bodyFrame,
      bodyAsset.palette,
      w,
      h,
      direction: direction,
    );
    final hairMinDstY = hats.isNotEmpty
        ? (isAngled
              ? (face.headTopY + 0.50 * (face.eyeY - face.headTopY)).round()
              : capCrownClipY(bodyFrame, cellHeight: h))
        : 0;

    final hairDyOffset = !isAngled
        ? -1.0
        : _angledHairDyOffset(appearance.hairId, bodyFrame.headRadiusPx);
    final hatDyOffset = isAngled ? -0.35 * bodyFrame.headRadiusPx : 0.0;
    final handBehind =
        direction == CharacterDirection8.left ||
        direction == CharacterDirection8.frontLeft;

    // 1. Backpack and hand gear behind the body.
    if (hasBackpack && !direction.isRearFacing) {
      _compositeBackpack8(
        dst: dst,
        w: w,
        h: h,
        pack: pack,
        bodyFrame: bodyFrame,
        viewDirection: direction,
        accentRamp: accentRamp,
        accentRgb: accentRgb,
      );
    }
    if (handBehind) {
      _compositeHandGear8(
        dst,
        w,
        h,
        handGear,
        bodyFrame,
        direction,
        accentRamp,
        accentRgb,
      );
    }

    // 2. Hair back layer behind body.
    if (hairDir != null) {
      _compositeHairLayer(
        dst: dst,
        w: w,
        h: h,
        bodyFrame: bodyFrame,
        hairDir: hairDir,
        isBack: true,
        hairPalette: hairPalette,
        hairRgb: hairRgb,
        dyOffset: hairDyOffset,
        minDstY: hairMinDstY,
      );
    }

    // 3. Body layer (supporting profile stance split below the neck).
    final profile = stance == null || stance == direction
        ? null
        : bodyAsset.framesFor8(pose, stance);
    final torso = profile == null || profile.isEmpty
        ? bodyFrame
        : profile[frameIndex % profile.length];
    final neck = (bodyFrame.headY + bodyFrame.headRadiusPx).round().clamp(0, h);
    final split = identical(torso, bodyFrame) ? 0 : neck * w;
    final splitOverallsDenim = appearance.bodyId == 'body_kid_overalls';
    if (split > 0) {
      _blitBodyCell(
        dst: dst,
        pixelCount: split,
        cell: bodyFrame,
        bodyPalette: bodyPalette,
        skinRgb: skinRgb,
        hairRgb: hairRgb,
        primaryRgb: primaryRgb,
        accentRgb: accentRgb,
        splitOverallsDenim: splitOverallsDenim,
      );
    }
    _blitBodyCell(
      dst: dst,
      start: split,
      pixelCount: pixelCount,
      cell: torso,
      bodyPalette: bodyPalette,
      skinRgb: skinRgb,
      hairRgb: hairRgb,
      primaryRgb: primaryRgb,
      accentRgb: accentRgb,
      splitOverallsDenim: splitOverallsDenim,
    );
    cleanShoeWhiteHalo(
      dst,
      torso.indices,
      bodyAsset.palette,
      bodyPalette,
      w,
      h,
      bodyCell: torso,
    );
    final isFrontOrThreeQuarter =
        direction == CharacterDirection8.front ||
        direction == CharacterDirection8.frontLeft ||
        direction == CharacterDirection8.frontRight;
    applySexAppearance(
      dst: dst,
      headIndices: bodyFrame.indices,
      torsoIndices: torso.indices,
      w: w,
      h: h,
      sex: appearance.sex,
      bodyId: appearance.bodyId,
      isRear: direction.isRearFacing,
      isFrontOrThreeQuarter: isFrontOrThreeQuarter,
      isProfileLeft: direction == CharacterDirection8.left,
      isProfileRight: direction == CharacterDirection8.right,
      face: face,
      skinRamp: skinRamp,
      hairRamp: hairRamp,
      bodyPalette: bodyPalette,
      headX: bodyFrame.headX,
      headRadiusPx: bodyFrame.headRadiusPx,
      headCell: bodyFrame,
      torsoCell: torso,
    );

    // 4. Backpack in front of body when rear-facing.
    if (hasBackpack && direction.isRearFacing) {
      _compositeBackpack8(
        dst: dst,
        w: w,
        h: h,
        pack: pack,
        bodyFrame: bodyFrame,
        viewDirection: direction,
        accentRamp: accentRamp,
        accentRgb: accentRgb,
      );
    }

    // 5. Hair front layer over body.
    if (hairDir != null) {
      _compositeHairLayer(
        dst: dst,
        w: w,
        h: h,
        bodyFrame: bodyFrame,
        hairDir: hairDir,
        isBack: false,
        hairPalette: hairPalette,
        hairRgb: hairRgb,
        dyOffset: hairDyOffset,
        minDstY: hairMinDstY,
      );
    }

    // 6. Face gear, hidden when rear-facing.
    if (!direction.isRearFacing) {
      for (final g in faceGear) {
        _compositeGearOnHead8(
          dst,
          w,
          h,
          g,
          bodyFrame,
          direction,
          palette: pack.isSmooth
              ? Uint32List(0)
              : swapPalette(g.palette, hairRamp: hairRamp),
          hairRgb: hairRgb,
        );
      }
    }

    // 7. Hats and the cap on top, in the accent colour.
    final capVisorBottomY = hats.isNotEmpty
        ? _capVisorBottomLimitY(face, bodyFrame, isAngled: isAngled)
        : 0;
    for (final g in hats) {
      if (g.id == _capId) {
        _compositeCap(
          dst: dst,
          w: w,
          h: h,
          gear: g,
          bodyFrame: bodyFrame,
          direction: direction,
          face: face,
          accentRamp: accentRamp,
          accentRgb: accentRgb,
          visorLimitY: capVisorBottomY.toDouble(),
          isAngled: isAngled,
        );
      } else {
        _compositeGearOnHead8(
          dst,
          w,
          h,
          g,
          bodyFrame,
          direction,
          palette: pack.isSmooth
              ? Uint32List(0)
              : swapPalette(g.palette, accentRamp: accentRamp),
          accentRgb: accentRgb,
          dyOffset: hatDyOffset,
        );
      }
    }

    // 8. Glasses after hats/cap so they never vanish under a cap, hidden when rear-facing.
    if (!direction.isRearFacing) {
      _compositeGlasses(
        dst: dst,
        w: w,
        h: h,
        glasses: glasses,
        bodyFrame: bodyFrame,
        direction: direction,
        face: face,
        minDstY: capVisorBottomY,
        isAngled: isAngled,
      );
    }

    // 9. Hand gear in front of the body when not on the far left side.
    if (!handBehind) {
      _compositeHandGear8(
        dst,
        w,
        h,
        handGear,
        bodyFrame,
        direction,
        accentRamp,
        accentRgb,
      );
    }

    return dst;
  }

  static const String _capId = 'acc_cap';

  static double _angledHairDyOffset(String hairId, double headRadiusPx) =>
      switch (hairId) {
        'hair_braids' => 0.08 * headRadiusPx,
        'hair_bun' => -0.42 * headRadiusPx,
        'hair_short_messy' => -0.60 * headRadiusPx,
        _ => -0.58 * headRadiusPx,
      };

  static int _capVisorBottomLimitY(
    HeadFaceMetrics face,
    CreatorSpriteCell bodyFrame, {
    required bool isAngled,
  }) => isAngled
      ? (face.eyeY - 0.24 * bodyFrame.headRadiusPx).floor()
      : (face.eyeY - 1.5).floor();

  static void _blitBodyCell({
    required Uint32List dst,
    required int pixelCount,
    int start = 0,
    required CreatorSpriteCell cell,
    required Uint32List bodyPalette,
    required SmoothRgb skinRgb,
    required SmoothRgb hairRgb,
    required SmoothRgb primaryRgb,
    required SmoothRgb accentRgb,
    bool splitOverallsDenim = false,
  }) {
    if (cell.isSmooth) {
      final px = recolorSmoothCell(
        colorPixels: cell.smoothColorPixels,
        maskRgba: cell.smoothMaskRgba,
        skin: skinRgb,
        hair: hairRgb,
        primary: primaryRgb,
        accent: accentRgb,
        splitOverallsDenim: splitOverallsDenim,
      );
      blitRgbaFullCell(
        dst: dst,
        pixelCount: pixelCount,
        start: start,
        srcPixels: px,
      );
    } else {
      blitIndexedFullCell(
        dst: dst,
        pixelCount: pixelCount,
        start: start,
        srcIndices: cell.indices,
        srcPalette: bodyPalette,
      );
    }
  }

  static void _compositeHairLayer({
    required Uint32List dst,
    required int w,
    required int h,
    required CreatorSpriteCell bodyFrame,
    required CreatorHairDirectionData hairDir,
    required bool isBack,
    required Uint32List? hairPalette,
    required SmoothRgb hairRgb,
    required double dyOffset,
    required int minDstY,
  }) {
    final scale =
        math.max(1.0, bodyFrame.headRadiusPx) /
        math.max(1.0, hairDir.headRadiusPx);
    if (hairDir.isSmooth) {
      final srcPixels = recolorSmoothCell(
        colorPixels: isBack
            ? hairDir.smoothBackColorPixels
            : hairDir.smoothFrontColorPixels,
        maskRgba: isBack
            ? hairDir.smoothBackMaskRgba
            : hairDir.smoothFrontMaskRgba,
        hair: hairRgb,
      );
      compositeScaledRgba(
        dst: dst,
        w: w,
        h: h,
        srcPixels: srcPixels,
        targetX: bodyFrame.headX,
        targetY: bodyFrame.headY + dyOffset,
        sourceX: hairDir.headX,
        sourceY: hairDir.headY,
        scale: scale,
        minDstY: minDstY,
      );
    } else if (hairPalette != null) {
      compositeScaledIndexed(
        dst: dst,
        w: w,
        h: h,
        srcIndices: isBack ? hairDir.back : hairDir.front,
        srcPalette: hairPalette,
        targetX: bodyFrame.headX,
        targetY: bodyFrame.headY + dyOffset,
        sourceX: hairDir.headX,
        sourceY: hairDir.headY,
        scale: scale,
        minDstY: minDstY,
      );
    }
  }

  static void _compositeCap({
    required Uint32List dst,
    required int w,
    required int h,
    required CreatorGearAsset gear,
    required CreatorSpriteCell bodyFrame,
    required CharacterDirection8 direction,
    required HeadFaceMetrics face,
    required Uint32List accentRamp,
    required SmoothRgb accentRgb,
    required double visorLimitY,
    required bool isAngled,
  }) {
    final capCell = gear.forDirection8(direction);
    if (capCell == null) return;
    final bounds = gearContentBounds(capCell, w, h);
    final isProfile =
        direction == CharacterDirection8.left ||
        direction == CharacterDirection8.right;
    final isSide =
        isProfile ||
        direction == CharacterDirection8.frontLeft ||
        direction == CharacterDirection8.frontRight;
    final capScaleMult = isAngled
        ? (isSide ? 1.10 : 1.06)
        : (isProfile ? 1.16 : 1.08);
    final capScale =
        capScaleMult *
        math.max(1.0, bodyFrame.headRadiusPx) /
        math.max(1.0, capCell.headRadiusPx);
    final srcTopRel = bounds.minY - capCell.headY;
    final srcBotRel = (bounds.maxY + 0.5) - capCell.headY;
    final maxTargetY = visorLimitY - srcBotRel * capScale;
    final crownOffset = isAngled ? 3.0 : 1.0;
    final maxCrownTargetY =
        (face.headTopY - crownOffset) - srcTopRel * capScale;
    final capTargetY = math.min(maxTargetY, maxCrownTargetY);
    final capDx = !isAngled
        ? 0.0
        : switch (direction) {
            CharacterDirection8.right || CharacterDirection8.frontRight => 2.0,
            CharacterDirection8.left || CharacterDirection8.frontLeft => -2.0,
            _ => 0.0,
          };
    _compositeHeadAlignedCell(
      dst: dst,
      w: w,
      h: h,
      bodyFrame: bodyFrame,
      cell: capCell,
      srcPalette: capCell.isSmooth
          ? Uint32List(0)
          : swapPalette(gear.palette, accentRamp: accentRamp),
      accentRgb: accentRgb,
      dxOffset: capDx,
      dyOffset: capTargetY - bodyFrame.headY,
      scaleMultiplier: capScaleMult,
    );
  }

  static void _compositeGlasses({
    required Uint32List dst,
    required int w,
    required int h,
    required List<CreatorGearAsset> glasses,
    required CreatorSpriteCell bodyFrame,
    required CharacterDirection8 direction,
    required HeadFaceMetrics face,
    required int minDstY,
    required bool isAngled,
  }) {
    final effectiveDir =
        (!isAngled &&
            (direction == CharacterDirection8.frontRight ||
                direction == CharacterDirection8.frontLeft))
        ? CharacterDirection8.front
        : direction;
    final isThreeQuarter =
        effectiveDir == CharacterDirection8.frontRight ||
        effectiveDir == CharacterDirection8.frontLeft;
    final isProfile =
        effectiveDir == CharacterDirection8.left ||
        effectiveDir == CharacterDirection8.right;

    int? headSilMinX;
    int? headSilMaxX;
    if (isThreeQuarter) {
      final ey = face.eyeY.round().clamp(0, h - 1);
      final row = ey * w;
      final smoothBody = bodyFrame.isSmooth
          ? bodyFrame.smoothColorPixels
          : null;
      var minX = w;
      var maxX = -1;
      for (var x = 0; x < w; x++) {
        final opaque = smoothBody != null
            ? ((smoothBody[row + x] >>> 24) & 0xFF) > 128
            : bodyFrame.indices[row + x] != 0;
        if (opaque) {
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
        }
      }
      if (maxX >= minX) {
        headSilMinX = minX;
        headSilMaxX = maxX;
      }
    }

    for (final g in glasses) {
      final cell = g.forDirection8(effectiveDir);
      if (cell == null) continue;
      final bounds = gearContentBounds(cell, w, h);
      final lens = lensOpeningBounds(cell, g.palette, w, h);
      final srcMidX = (bounds.minX + bounds.maxX) * 0.5;
      final srcMidY = (bounds.minY + bounds.maxY) * 0.5;
      final lensMidX = lens.hasLensPixels
          ? (lens.minX + lens.maxX) * 0.5
          : srcMidX;
      final lensMidY = lens.hasLensPixels
          ? (lens.minY + lens.maxY) * 0.5
          : srcMidY;

      final double sourceX;
      double targetX;
      switch (effectiveDir) {
        case CharacterDirection8.right:
          sourceX = (bounds.maxX - 4.0)
              .clamp(srcMidX, bounds.maxX.toDouble())
              .toDouble();
          targetX = face.eyeCenterX;
        case CharacterDirection8.left:
          sourceX = (bounds.minX + 4.0)
              .clamp(bounds.minX.toDouble(), srcMidX)
              .toDouble();
          targetX = face.eyeCenterX;
        case CharacterDirection8.frontRight:
        case CharacterDirection8.frontLeft:
          sourceX = lens.hasLensPixels ? lensMidX : cell.headX;
          final dirSign = effectiveDir == CharacterDirection8.frontRight
              ? 1.0
              : -1.0;
          targetX =
              bodyFrame.headX +
              dirSign *
                  (lens.hasLensPixels
                      ? 0.50 * math.max(1.0, bodyFrame.headRadiusPx)
                      : 1.5);
        default:
          sourceX = lensMidX;
          targetX = face.eyeCenterX;
      }

      final wideProfile = isProfile && (bounds.maxX - bounds.minX > 18);
      final scaleMult = wideProfile ? 0.52 : 0.78;
      var scale =
          scaleMult *
          math.max(1.0, bodyFrame.headRadiusPx) /
          math.max(1.0, cell.headRadiusPx);

      if (isThreeQuarter && headSilMinX != null && headSilMaxX != null) {
        final srcWidth = (bounds.maxX - bounds.minX).toDouble();
        final headW = (headSilMaxX - headSilMinX).toDouble();
        if (srcWidth > 0 && headW > 0 && srcWidth * scale > headW * 0.94) {
          scale = (headW * 0.94) / srcWidth;
        }
        final dstMinX = targetX + (bounds.minX - sourceX) * scale;
        final dstMaxX = targetX + (bounds.maxX - sourceX) * scale;
        if (dstMinX < headSilMinX) {
          targetX += headSilMinX - dstMinX;
        } else if (dstMaxX > headSilMaxX) {
          targetX -= dstMaxX - headSilMaxX;
        }
      }

      final isTranslucent =
          g.id == 'acc_glasses_round' || g.id == 'acc_glasses_rect';
      if (cell.isSmooth) {
        final srcPixels = recolorSmoothCell(
          colorPixels: cell.smoothColorPixels,
          maskRgba: cell.smoothMaskRgba,
          translucentGlass: isTranslucent,
        );
        compositeScaledRgba(
          dst: dst,
          w: w,
          h: h,
          srcPixels: srcPixels,
          targetX: targetX,
          targetY: face.eyeY,
          sourceX: sourceX,
          sourceY: lensMidY,
          scale: scale,
          minDstY: minDstY,
          clipOuterHalo: isProfile,
        );
      } else {
        final glassesPalette = isTranslucent
            ? translucentGlassPalette(g.palette)
            : g.palette;
        compositeScaledIndexed(
          dst: dst,
          w: w,
          h: h,
          srcIndices: cell.indices,
          srcPalette: glassesPalette,
          targetX: targetX,
          targetY: face.eyeY,
          sourceX: sourceX,
          sourceY: lensMidY,
          scale: scale,
          minDstY: minDstY,
          clipOuterHalo: isProfile,
        );
      }
    }
  }

  static void _compositeGearOnHead8(
    Uint32List dst,
    int w,
    int h,
    CreatorGearAsset gear,
    CreatorSpriteCell bodyFrame,
    CharacterDirection8 direction, {
    required Uint32List palette,
    SmoothRgb? hairRgb,
    SmoothRgb? accentRgb,
    double dxOffset = 0.0,
    double dyOffset = 0.0,
    double scaleMultiplier = 1.0,
    bool skipOutlineIndex = false,
  }) {
    final cell = gear.forDirection8(direction);
    if (cell == null) return;
    _compositeHeadAlignedCell(
      dst: dst,
      w: w,
      h: h,
      bodyFrame: bodyFrame,
      cell: cell,
      srcPalette: palette,
      hairRgb: hairRgb,
      accentRgb: accentRgb,
      dxOffset: dxOffset,
      dyOffset: dyOffset,
      scaleMultiplier: scaleMultiplier,
      skipOutlineIndex: skipOutlineIndex,
    );
  }

  static void _compositeCellLayer({
    required Uint32List dst,
    required int w,
    required int h,
    required CreatorSpriteCell cell,
    required Uint32List palette,
    required SmoothRgb accentRgb,
    required double targetX,
    required double targetY,
    required double scale,
  }) {
    if (cell.isSmooth) {
      final srcPixels = recolorSmoothCell(
        colorPixels: cell.smoothColorPixels,
        maskRgba: cell.smoothMaskRgba,
        accent: accentRgb,
      );
      compositeScaledRgba(
        dst: dst,
        w: w,
        h: h,
        srcPixels: srcPixels,
        targetX: targetX,
        targetY: targetY,
        sourceX: cell.headX,
        sourceY: cell.headY,
        scale: scale,
      );
    } else {
      compositeScaledIndexed(
        dst: dst,
        w: w,
        h: h,
        srcIndices: cell.indices,
        srcPalette: palette,
        targetX: targetX,
        targetY: targetY,
        sourceX: cell.headX,
        sourceY: cell.headY,
        scale: scale,
      );
    }
  }

  static void _compositeHandGear8(
    Uint32List dst,
    int w,
    int h,
    List<CreatorGearAsset> handGear,
    CreatorSpriteCell bodyFrame,
    CharacterDirection8 direction,
    Uint32List accentRamp,
    SmoothRgb accentRgb,
  ) {
    final hx = bodyFrame.handX;
    final hy = bodyFrame.handY;
    if (hx == null || hy == null) return;
    for (final g in handGear) {
      final cell = g.forDirection8(direction);
      if (cell == null) continue;
      _compositeCellLayer(
        dst: dst,
        w: w,
        h: h,
        cell: cell,
        palette: cell.isSmooth
            ? Uint32List(0)
            : swapPalette(g.palette, accentRamp: accentRamp),
        accentRgb: accentRgb,
        targetX: hx,
        targetY: hy,
        scale:
            math.max(1.0, bodyFrame.headRadiusPx) /
            math.max(1.0, cell.headRadiusPx),
      );
    }
  }

  static void _compositeBackpack8({
    required Uint32List dst,
    required int w,
    required int h,
    required CreatorSpritePack pack,
    required CreatorSpriteCell bodyFrame,
    required CharacterDirection8 viewDirection,
    required Uint32List accentRamp,
    required SmoothRgb accentRgb,
  }) {
    final backpackAsset = pack.gears['acc_backpack'];
    if (backpackAsset == null) return;
    final cell = backpackAsset.forDirection8(viewDirection.opposite);
    if (cell == null) return;
    final baseY = pack.isAngled ? 13.0 : 15.0;
    final (double dx, double dy) = switch (viewDirection) {
      CharacterDirection8.front => (0.0, baseY),
      CharacterDirection8.frontRight => (-3.5, baseY),
      CharacterDirection8.right => (-4.5, baseY + 0.5),
      CharacterDirection8.backRight => (-2.5, baseY + 0.5),
      CharacterDirection8.back => (0.0, baseY + 0.5),
      CharacterDirection8.backLeft => (2.5, baseY + 0.5),
      CharacterDirection8.left => (4.5, baseY + 0.5),
      CharacterDirection8.frontLeft => (3.5, baseY),
    };
    _compositeCellLayer(
      dst: dst,
      w: w,
      h: h,
      cell: cell,
      palette: cell.isSmooth
          ? Uint32List(0)
          : swapPalette(backpackAsset.palette, accentRamp: accentRamp),
      accentRgb: accentRgb,
      targetX: bodyFrame.headX + dx * (w / 48.0),
      targetY: bodyFrame.headY + dy * (h / 64.0),
      scale: pack.isAngled ? 0.26 : 0.34,
    );
  }

  static void _compositeGearOnHead(
    Uint32List dst,
    int w,
    int h,
    CreatorGearAsset gear,
    CreatorSpriteCell bodyFrame,
    CreatorDirection direction, {
    required Uint32List palette,
    SmoothRgb? hairRgb,
    SmoothRgb? accentRgb,
    double dyOffset = 0.0,
  }) {
    final cell = gear.forDirection(direction);
    if (cell == null) return;
    _compositeHeadAlignedCell(
      dst: dst,
      w: w,
      h: h,
      bodyFrame: bodyFrame,
      cell: cell,
      srcPalette: palette,
      hairRgb: hairRgb,
      accentRgb: accentRgb,
      dyOffset: dyOffset,
    );
  }

  static void _compositeHandGear(
    Uint32List dst,
    int w,
    int h,
    List<CreatorGearAsset> handGear,
    CreatorSpriteCell bodyFrame,
    CreatorDirection direction,
    Uint32List accentRamp,
    SmoothRgb accentRgb,
  ) => _compositeHandGear8(
    dst,
    w,
    h,
    handGear,
    bodyFrame,
    CharacterDirection8.fromCardinal(direction),
    accentRamp,
    accentRgb,
  );

  static void _compositeBackpack({
    required Uint32List dst,
    required int w,
    required int h,
    required CreatorSpritePack pack,
    required CreatorSpriteCell bodyFrame,
    required CreatorDirection viewDirection,
    required Uint32List accentRamp,
    required SmoothRgb accentRgb,
  }) => _compositeBackpack8(
    dst: dst,
    w: w,
    h: h,
    pack: pack,
    bodyFrame: bodyFrame,
    viewDirection: CharacterDirection8.fromCardinal(viewDirection),
    accentRamp: accentRamp,
    accentRgb: accentRgb,
  );

  static void _compositeHeadAlignedCell({
    required Uint32List dst,
    required int w,
    required int h,
    required CreatorSpriteCell bodyFrame,
    required CreatorSpriteCell cell,
    required Uint32List srcPalette,
    SmoothRgb? hairRgb,
    SmoothRgb? accentRgb,
    double dxOffset = 0.0,
    required double dyOffset,
    int minDstY = 0,
    double scaleMultiplier = 1.0,
    bool skipOutlineIndex = false,
  }) {
    final scale =
        scaleMultiplier *
        math.max(1.0, bodyFrame.headRadiusPx) /
        math.max(1.0, cell.headRadiusPx);
    if (cell.isSmooth) {
      final srcPixels = recolorSmoothCell(
        colorPixels: cell.smoothColorPixels,
        maskRgba: cell.smoothMaskRgba,
        hair: hairRgb,
        accent: accentRgb,
      );
      compositeScaledRgba(
        dst: dst,
        w: w,
        h: h,
        srcPixels: srcPixels,
        targetX: bodyFrame.headX + dxOffset,
        targetY: bodyFrame.headY + dyOffset,
        sourceX: cell.headX,
        sourceY: cell.headY,
        scale: scale,
        minDstY: minDstY,
      );
    } else {
      compositeScaledIndexed(
        dst: dst,
        w: w,
        h: h,
        srcIndices: cell.indices,
        srcPalette: srcPalette,
        targetX: bodyFrame.headX + dxOffset,
        targetY: bodyFrame.headY + dyOffset,
        sourceX: cell.headX,
        sourceY: cell.headY,
        scale: scale,
        minDstY: minDstY,
        skipOutlineIndex: skipOutlineIndex,
      );
    }
  }

  /// Exposes scaled premultiplied bilinear / nearest-neighbor compositing for unit tests.
  @visibleForTesting
  static void compositeScaledForTest({
    required Uint32List dst,
    required int w,
    required int h,
    required Uint8List srcIndices,
    required Uint32List srcPalette,
    required double targetX,
    required double targetY,
    required double sourceX,
    required double sourceY,
    required double scale,
    int minDstY = 0,
    bool skipOutlineIndex = false,
    bool? bilinear,
  }) => compositeScaledIndexed(
    dst: dst,
    w: w,
    h: h,
    srcIndices: srcIndices,
    srcPalette: srcPalette,
    targetX: targetX,
    targetY: targetY,
    sourceX: sourceX,
    sourceY: sourceY,
    scale: scale,
    minDstY: minDstY,
    skipOutlineIndex: skipOutlineIndex,
    bilinear: bilinear,
  );
}
