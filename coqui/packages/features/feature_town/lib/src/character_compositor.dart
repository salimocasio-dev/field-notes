import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/character_face_styling.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:material_ui/material_ui.dart' show Color;

/// Pure-Dart layered sprite compositor producing `0xAABBGGRR` pixels
/// with O(1) palette swaps and Porter-Duff alpha-over blending.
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

  static Uint32List _rampForId(String id, List<CharacterSwatchOption> group) {
    for (final option in group) {
      if (option.id == id) return rampFromColor(option.color);
    }
    return rampFromColor(group.first.color);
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

  /// Composites [appearance] at [direction], [pose], and [frameIndex] from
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

    final skinRamp = _rampForId(
      appearance.skinToneId,
      TownCharacterSwatches.skinTones,
    );
    final hairRamp = _rampForId(
      appearance.hairColorId,
      TownCharacterSwatches.hairColors,
    );
    final primaryRamp = _rampForId(
      appearance.primaryColorId,
      TownCharacterSwatches.primaryColors,
    );
    final accentRamp = _rampForId(
      appearance.accentColorId,
      TownCharacterSwatches.accentColors,
    );

    final bodyPalette = swapPalette(
      bodyAsset.palette,
      skinRamp: skinRamp,
      hairRamp: hairRamp,
      primaryRamp: primaryRamp,
      accentRamp: accentRamp,
    );

    final hairAsset = pack.hairs[appearance.hairId];
    final hairDir = hairAsset?.forDirection(direction);
    final hairPalette = hairAsset == null
        ? null
        : swapPalette(hairAsset.palette, hairRamp: hairRamp);

    final hasBackpack = appearance.gearIds.contains('acc_backpack');
    // The worn gear, by mount, in the order the look keeps it.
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
    final hairMinDstY = hats.isNotEmpty
        ? capCrownClipY(bodyFrame, cellHeight: h)
        : 0;

    // 1. Backpack and hand gear behind the body: the backpack unless facing
    // away, hand gear in the left view (the right hand is on the far side).
    if (hasBackpack && direction != CreatorDirection.back) {
      _compositeBackpack(
        dst: dst,
        w: w,
        h: h,
        pack: pack,
        bodyFrame: bodyFrame,
        viewDirection: direction,
        accentRamp: accentRamp,
      );
    }
    if (direction == CreatorDirection.left) {
      _compositeHandGear(dst, w, h, handGear, bodyFrame, direction, accentRamp);
    }

    // 2. Hair back layer behind body.
    if (hairDir != null && hairPalette != null) {
      _compositeHeadAligned(
        dst: dst,
        w: w,
        h: h,
        bodyFrame: bodyFrame,
        srcIndices: hairDir.back,
        srcPalette: hairPalette,
        srcHeadX: hairDir.headX,
        srcHeadY: hairDir.headY,
        srcHeadRadiusPx: hairDir.headRadiusPx,
        dyOffset: -1.0,
        minDstY: hairMinDstY,
      );
    }

    // 3. Body layer.
    _blitFullCell(
      dst: dst,
      pixelCount: pixelCount,
      srcIndices: bodyFrame.indices,
      srcPalette: bodyPalette,
    );
    cleanShoeWhiteHalo(
      dst,
      bodyFrame.indices,
      bodyAsset.palette,
      bodyPalette,
      w,
      h,
    );
    final dir8 = CharacterDirection8.fromCardinal(direction);
    final face = faceMetricsForCell(
      bodyFrame,
      bodyAsset.palette,
      w,
      h,
      direction: dir8,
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
      );
    }

    // 5. Hair front layer over body.
    if (hairDir != null && hairPalette != null) {
      _compositeHeadAligned(
        dst: dst,
        w: w,
        h: h,
        bodyFrame: bodyFrame,
        srcIndices: hairDir.front,
        srcPalette: hairPalette,
        srcHeadX: hairDir.headX,
        srcHeadY: hairDir.headY,
        srcHeadRadiusPx: hairDir.headRadiusPx,
        dyOffset: -1.0,
        minDstY: hairMinDstY,
      );
    }

    // 6. Face gear (beard, then mustache over it) in the hair colour,
    // hidden when facing away.
    if (direction != CreatorDirection.back) {
      for (final g in faceGear) {
        _compositeGearOnHead(
          dst,
          w,
          h,
          g,
          bodyFrame,
          direction,
          palette: swapPalette(g.palette, hairRamp: hairRamp),
        );
      }
    }

    // 7. Hats and the cap on top, in the accent colour.
    final capVisorBottomY = hats.isNotEmpty
        ? _capVisorBottomLimitY(face, bodyFrame, isAngled: false)
        : 0;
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
          visorLimitY: capVisorBottomY.toDouble(),
          isAngled: false,
        );
      } else {
        _compositeGearOnHead(
          dst,
          w,
          h,
          g,
          bodyFrame,
          direction,
          palette: swapPalette(g.palette, accentRamp: accentRamp),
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
        isAngled: false,
      );
    }

    // 9. Hand gear in front of the body in every view but the left.
    if (direction != CreatorDirection.left) {
      _compositeHandGear(dst, w, h, handGear, bodyFrame, direction, accentRamp);
    }

    return dst;
  }

  /// Composites [rawAppearance] at 8-way [direction], [pose], and [frameIndex]
  /// from [pack] (angled 30°-pitched bundle or 4-way fallback) into [out].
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

    final skinRamp = _rampForId(
      appearance.skinToneId,
      TownCharacterSwatches.skinTones,
    );
    final hairRamp = _rampForId(
      appearance.hairColorId,
      TownCharacterSwatches.hairColors,
    );
    final primaryRamp = _rampForId(
      appearance.primaryColorId,
      TownCharacterSwatches.primaryColors,
    );
    final accentRamp = _rampForId(
      appearance.accentColorId,
      TownCharacterSwatches.accentColors,
    );

    final bodyPalette = swapPalette(
      bodyAsset.palette,
      skinRamp: skinRamp,
      hairRamp: hairRamp,
      primaryRamp: primaryRamp,
      accentRamp: accentRamp,
    );
    final isAngled = pack.isAngled;
    if (isAngled && appearance.bodyId == 'body_kid_overalls') {
      bodyPalette[10] = accentRamp[1];
      bodyPalette[11] = accentRamp[2];
      bodyPalette[12] = primaryRamp[2];
      bodyPalette[13] = primaryRamp[3];
    }

    final hairAsset = pack.hairs[appearance.hairId];
    final hairDir = hairAsset?.forDirection8(direction);
    final hairPalette = hairAsset == null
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
        : switch (appearance.hairId) {
            'hair_braids' => 0.08 * bodyFrame.headRadiusPx,
            'hair_bun' => -0.42 * bodyFrame.headRadiusPx,
            'hair_short_messy' => -0.60 * bodyFrame.headRadiusPx,
            _ => -0.58 * bodyFrame.headRadiusPx,
          };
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
      );
    }

    // 2. Hair back layer behind body.
    if (hairDir != null && hairPalette != null) {
      _compositeHeadAligned(
        dst: dst,
        w: w,
        h: h,
        bodyFrame: bodyFrame,
        srcIndices: hairDir.back,
        srcPalette: hairPalette,
        srcHeadX: hairDir.headX,
        srcHeadY: hairDir.headY,
        srcHeadRadiusPx: hairDir.headRadiusPx,
        dyOffset: hairDyOffset,
        minDstY: hairMinDstY,
      );
    }

    // The profile has a single visible resting arm. When the far arm is
    // raised, use the complete profile below the neck and retain the actual
    // gaze, hair and glasses. Never carve out a limb from a finished sprite.
    final profile = stance == null || stance == direction
        ? null
        : bodyAsset.framesFor8(pose, stance);
    final torso = profile == null || profile.isEmpty
        ? bodyFrame
        : profile[frameIndex % profile.length];
    final neck = (bodyFrame.headY + bodyFrame.headRadiusPx).round().clamp(0, h);
    final split = identical(torso, bodyFrame) ? 0 : neck * w;
    if (split > 0) {
      _blitFullCell(
        dst: dst,
        pixelCount: split,
        srcIndices: bodyFrame.indices,
        srcPalette: bodyPalette,
      );
    }
    _blitFullCell(
      dst: dst,
      start: split,
      pixelCount: pixelCount,
      srcIndices: torso.indices,
      srcPalette: bodyPalette,
    );
    cleanShoeWhiteHalo(
      dst,
      torso.indices,
      bodyAsset.palette,
      bodyPalette,
      w,
      h,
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
      );
    }

    // 5. Hair front layer over body.
    if (hairDir != null && hairPalette != null) {
      _compositeHeadAligned(
        dst: dst,
        w: w,
        h: h,
        bodyFrame: bodyFrame,
        srcIndices: hairDir.front,
        srcPalette: hairPalette,
        srcHeadX: hairDir.headX,
        srcHeadY: hairDir.headY,
        srcHeadRadiusPx: hairDir.headRadiusPx,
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
          palette: swapPalette(g.palette, hairRamp: hairRamp),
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
          palette: swapPalette(g.palette, accentRamp: accentRamp),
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
      );
    }

    return dst;
  }

  static const String _capId = 'acc_cap';

  static int _capVisorBottomLimitY(
    HeadFaceMetrics face,
    CreatorSpriteCell bodyFrame, {
    required bool isAngled,
  }) => isAngled
      ? (face.eyeY - 0.24 * bodyFrame.headRadiusPx).floor()
      : (face.eyeY - 1.5).floor();

  static void _compositeCap({
    required Uint32List dst,
    required int w,
    required int h,
    required CreatorGearAsset gear,
    required CreatorSpriteCell bodyFrame,
    required CharacterDirection8 direction,
    required HeadFaceMetrics face,
    required Uint32List accentRamp,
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
    _compositeHeadAligned(
      dst: dst,
      w: w,
      h: h,
      bodyFrame: bodyFrame,
      srcIndices: capCell.indices,
      srcPalette: swapPalette(gear.palette, accentRamp: accentRamp),
      srcHeadX: capCell.headX,
      srcHeadY: capCell.headY,
      srcHeadRadiusPx: capCell.headRadiusPx,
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
      var minX = w;
      var maxX = -1;
      for (var x = 0; x < w; x++) {
        if (bodyFrame.indices[row + x] != 0) {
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
          sourceX = (bounds.maxX - 3.0)
              .clamp(srcMidX, bounds.maxX.toDouble())
              .toDouble();
          targetX = face.eyeCenterX;
        case CharacterDirection8.left:
          sourceX = (bounds.minX + 3.0)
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
      final scale =
          scaleMult *
          math.max(1.0, bodyFrame.headRadiusPx) /
          math.max(1.0, cell.headRadiusPx);

      if (isThreeQuarter && headSilMinX != null && headSilMaxX != null) {
        final dstMinX = targetX + (bounds.minX - sourceX) * scale;
        final dstMaxX = targetX + (bounds.maxX - sourceX) * scale;
        final gearW = dstMaxX - dstMinX;
        final headW = (headSilMaxX - headSilMinX).toDouble();
        if (gearW <= headW) {
          if (dstMinX < headSilMinX) {
            targetX += headSilMinX - dstMinX;
          } else if (dstMaxX > headSilMaxX) {
            targetX -= dstMaxX - headSilMaxX;
          }
        }
      }

      final glassesPalette =
          (g.id == 'acc_glasses_round' || g.id == 'acc_glasses_rect')
          ? translucentGlassPalette(g.palette)
          : g.palette;
      _compositeScaled(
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

  static void _compositeGearOnHead8(
    Uint32List dst,
    int w,
    int h,
    CreatorGearAsset gear,
    CreatorSpriteCell bodyFrame,
    CharacterDirection8 direction, {
    required Uint32List palette,
    double dxOffset = 0.0,
    double dyOffset = 0.0,
    double scaleMultiplier = 1.0,
    bool skipOutlineIndex = false,
  }) {
    final cell = gear.forDirection8(direction);
    if (cell == null) return;
    _compositeHeadAligned(
      dst: dst,
      w: w,
      h: h,
      bodyFrame: bodyFrame,
      srcIndices: cell.indices,
      srcPalette: palette,
      srcHeadX: cell.headX,
      srcHeadY: cell.headY,
      srcHeadRadiusPx: cell.headRadiusPx,
      dxOffset: dxOffset,
      dyOffset: dyOffset,
      scaleMultiplier: scaleMultiplier,
      skipOutlineIndex: skipOutlineIndex,
    );
  }

  static void _compositeHandGear8(
    Uint32List dst,
    int w,
    int h,
    List<CreatorGearAsset> handGear,
    CreatorSpriteCell bodyFrame,
    CharacterDirection8 direction,
    Uint32List accentRamp,
  ) {
    final hx = bodyFrame.handX;
    final hy = bodyFrame.handY;
    if (hx == null || hy == null) return;
    for (final g in handGear) {
      final cell = g.forDirection8(direction);
      if (cell == null) continue;
      _compositeScaled(
        dst: dst,
        w: w,
        h: h,
        srcIndices: cell.indices,
        srcPalette: swapPalette(g.palette, accentRamp: accentRamp),
        targetX: hx,
        targetY: hy,
        sourceX: cell.headX,
        sourceY: cell.headY,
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
  }) {
    final backpackAsset = pack.gears['acc_backpack'];
    if (backpackAsset == null) return;
    final srcDir = viewDirection.opposite;
    final cell = backpackAsset.forDirection8(srcDir);
    if (cell == null) return;
    final palette = swapPalette(backpackAsset.palette, accentRamp: accentRamp);

    final hx = bodyFrame.headX;
    final hy = bodyFrame.headY;
    final (double dx, double dy) = pack.isAngled
        ? switch (viewDirection) {
            CharacterDirection8.front => (0.0, 13.0),
            CharacterDirection8.frontRight => (-3.5, 13.0),
            CharacterDirection8.right => (-4.5, 13.5),
            CharacterDirection8.backRight => (-2.5, 13.5),
            CharacterDirection8.back => (0.0, 13.5),
            CharacterDirection8.backLeft => (2.5, 13.5),
            CharacterDirection8.left => (4.5, 13.5),
            CharacterDirection8.frontLeft => (3.5, 13.0),
          }
        : switch (viewDirection) {
            CharacterDirection8.front => (0.0, 15.0),
            CharacterDirection8.frontRight => (-3.5, 15.0),
            CharacterDirection8.right => (-4.5, 15.5),
            CharacterDirection8.backRight => (-2.5, 15.5),
            CharacterDirection8.back => (0.0, 15.5),
            CharacterDirection8.backLeft => (2.5, 15.5),
            CharacterDirection8.left => (4.5, 15.5),
            CharacterDirection8.frontLeft => (3.5, 15.0),
          };

    final sx = w / 48.0;
    final sy = h / 64.0;
    _compositeScaled(
      dst: dst,
      w: w,
      h: h,
      srcIndices: cell.indices,
      srcPalette: palette,
      targetX: hx + dx * sx,
      targetY: hy + dy * sy,
      sourceX: cell.headX,
      sourceY: cell.headY,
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
    double dyOffset = 0.0,
  }) {
    final cell = gear.forDirection(direction);
    if (cell == null) return;
    _compositeHeadAligned(
      dst: dst,
      w: w,
      h: h,
      bodyFrame: bodyFrame,
      srcIndices: cell.indices,
      srcPalette: palette,
      srcHeadX: cell.headX,
      srcHeadY: cell.headY,
      srcHeadRadiusPx: cell.headRadiusPx,
      dyOffset: dyOffset,
    );
  }

  /// Draws what is held in the right hand: the gear's grip point lands on the
  /// body frame's hand, scaled like head gear. Nothing is drawn when the body
  /// frame has no hand (a pack made before hands were packed).
  static void _compositeHandGear(
    Uint32List dst,
    int w,
    int h,
    List<CreatorGearAsset> handGear,
    CreatorSpriteCell bodyFrame,
    CreatorDirection direction,
    Uint32List accentRamp,
  ) {
    final hx = bodyFrame.handX;
    final hy = bodyFrame.handY;
    if (hx == null || hy == null) return;
    for (final g in handGear) {
      final cell = g.forDirection(direction);
      if (cell == null) continue;
      _compositeScaled(
        dst: dst,
        w: w,
        h: h,
        srcIndices: cell.indices,
        srcPalette: swapPalette(g.palette, accentRamp: accentRamp),
        targetX: hx,
        targetY: hy,
        sourceX: cell.headX,
        sourceY: cell.headY,
        scale:
            math.max(1.0, bodyFrame.headRadiusPx) /
            math.max(1.0, cell.headRadiusPx),
      );
    }
  }

  static void _compositeBackpack({
    required Uint32List dst,
    required int w,
    required int h,
    required CreatorSpritePack pack,
    required CreatorSpriteCell bodyFrame,
    required CreatorDirection viewDirection,
    required Uint32List accentRamp,
  }) {
    final backpackAsset = pack.gears['acc_backpack'];
    if (backpackAsset == null) return;
    final srcDir = switch (viewDirection) {
      CreatorDirection.front => CreatorDirection.back,
      CreatorDirection.right => CreatorDirection.left,
      CreatorDirection.left => CreatorDirection.right,
      CreatorDirection.back => CreatorDirection.front,
    };
    final cell = backpackAsset.forDirection(srcDir);
    if (cell == null) return;
    final palette = swapPalette(backpackAsset.palette, accentRamp: accentRamp);

    final hx = bodyFrame.headX;
    final hy = bodyFrame.headY;
    final (targetX, targetY) = switch (viewDirection) {
      CreatorDirection.front => (hx, hy + 15.0),
      CreatorDirection.right => (hx - 4.5, hy + 15.5),
      CreatorDirection.left => (hx + 4.5, hy + 15.5),
      CreatorDirection.back => (hx, hy + 15.5),
    };

    _compositeScaled(
      dst: dst,
      w: w,
      h: h,
      srcIndices: cell.indices,
      srcPalette: palette,
      targetX: targetX,
      targetY: targetY,
      sourceX: cell.headX,
      sourceY: cell.headY,
      scale: 0.34,
    );
  }

  static void _compositeHeadAligned({
    required Uint32List dst,
    required int w,
    required int h,
    required CreatorSpriteCell bodyFrame,
    required Uint8List srcIndices,
    required Uint32List srcPalette,
    required double srcHeadX,
    required double srcHeadY,
    required double srcHeadRadiusPx,
    double dxOffset = 0.0,
    required double dyOffset,
    int minDstY = 0,
    double scaleMultiplier = 1.0,
    bool skipOutlineIndex = false,
  }) {
    final scale =
        scaleMultiplier *
        math.max(1.0, bodyFrame.headRadiusPx) /
        math.max(1.0, srcHeadRadiusPx);
    _compositeScaled(
      dst: dst,
      w: w,
      h: h,
      srcIndices: srcIndices,
      srcPalette: srcPalette,
      targetX: bodyFrame.headX + dxOffset,
      targetY: bodyFrame.headY + dyOffset,
      sourceX: srcHeadX,
      sourceY: srcHeadY,
      scale: scale,
      minDstY: minDstY,
      skipOutlineIndex: skipOutlineIndex,
    );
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
  }) => _compositeScaled(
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

  static void _compositeScaled({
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
    bool clipOuterHalo = false,
  }) {
    if (!scale.isFinite || scale <= 0) return;
    final palLen = srcPalette.length;
    final srcLen = srcIndices.length;
    final useBilinear = bilinear ?? (w > 64);

    if (!useBilinear) {
      for (var py = math.max(0, minDstY); py < h; py++) {
        final sy = ((py - targetY) / scale + sourceY).round();
        if (sy < 0 || sy >= h) continue;
        final srcRow = sy * w;
        final dstRow = py * w;
        for (var px = 0; px < w; px++) {
          final sx = ((px - targetX) / scale + sourceX).round();
          if (sx < 0 || sx >= w) continue;
          final offset = srcRow + sx;
          if (offset >= srcLen) continue;
          final idx = srcIndices[offset];
          if (idx == 0 || (skipOutlineIndex && idx == 1) || idx >= palLen) {
            continue;
          }
          blendPixelOver(dst, dstRow + px, srcPalette[idx]);
        }
      }
      return;
    }

    int sample(int sx, int sy) {
      if (sx < 0 || sx >= w || sy < 0 || sy >= h) return 0;
      final offset = sy * w + sx;
      if (offset >= srcLen) return 0;
      final idx = srcIndices[offset];
      if (idx == 0 || (skipOutlineIndex && idx == 1) || idx >= palLen) {
        return 0;
      }
      return srcPalette[idx];
    }

    for (var py = math.max(0, minDstY); py < h; py++) {
      final srcY = (py - targetY) / scale + sourceY;
      final y0 = srcY.floor();
      final y1 = y0 + 1;
      if (y1 < 0 || y0 >= h) continue;
      final fy = srcY - y0;
      final invFy = 1.0 - fy;
      final dstRow = py * w;
      for (var px = 0; px < w; px++) {
        final srcX = (px - targetX) / scale + sourceX;
        final x0 = srcX.floor();
        final x1 = x0 + 1;
        if (x1 < 0 || x0 >= w) continue;
        final c00 = sample(x0, y0);
        final c10 = sample(x1, y0);
        final c01 = sample(x0, y1);
        final c11 = sample(x1, y1);
        if ((c00 | c10 | c01 | c11) == 0) continue;
        if (c00 == c10 && c00 == c01 && c00 == c11) {
          blendPixelOver(dst, dstRow + px, c00);
          continue;
        }
        final fx = srcX - x0;
        final invFx = 1.0 - fx;
        var sumA = 0.0;
        var sumPr = 0.0;
        var sumPg = 0.0;
        var sumPb = 0.0;
        if (c00 != 0) {
          final wa = invFx * invFy * ((c00 >>> 24) & 0xFF);
          sumA += wa;
          sumPr += wa * (c00 & 0xFF);
          sumPg += wa * ((c00 >>> 8) & 0xFF);
          sumPb += wa * ((c00 >>> 16) & 0xFF);
        }
        if (c10 != 0) {
          final wa = fx * invFy * ((c10 >>> 24) & 0xFF);
          sumA += wa;
          sumPr += wa * (c10 & 0xFF);
          sumPg += wa * ((c10 >>> 8) & 0xFF);
          sumPb += wa * ((c10 >>> 16) & 0xFF);
        }
        if (c01 != 0) {
          final wa = invFx * fy * ((c01 >>> 24) & 0xFF);
          sumA += wa;
          sumPr += wa * (c01 & 0xFF);
          sumPg += wa * ((c01 >>> 8) & 0xFF);
          sumPb += wa * ((c01 >>> 16) & 0xFF);
        }
        if (c11 != 0) {
          final wa = fx * fy * ((c11 >>> 24) & 0xFF);
          sumA += wa;
          sumPr += wa * (c11 & 0xFF);
          sumPg += wa * ((c11 >>> 8) & 0xFF);
          sumPb += wa * ((c11 >>> 16) & 0xFF);
        }
        final outA = sumA.round().clamp(0, 255);
        if (outA < 16) continue;
        if (clipOuterHalo && outA < 144 && (dst[dstRow + px] >>> 24) == 0) {
          continue;
        }
        final outR = (sumPr / sumA).round().clamp(0, 255);
        final outG = (sumPg / sumA).round().clamp(0, 255);
        final outB = (sumPb / sumA).round().clamp(0, 255);
        blendPixelOver(
          dst,
          dstRow + px,
          (outA << 24) | (outB << 16) | (outG << 8) | outR,
        );
      }
    }
  }

  static void _blitFullCell({
    required Uint32List dst,
    required int pixelCount,
    int start = 0,
    required Uint8List srcIndices,
    required Uint32List srcPalette,
  }) {
    final len = math.min(pixelCount, srcIndices.length);
    for (var i = start; i < len; i++) {
      final idx = srcIndices[i];
      if (idx == 0 || idx >= srcPalette.length) continue;
      blendPixelOver(dst, i, srcPalette[idx]);
    }
  }
}
