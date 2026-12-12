import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:material_ui/material_ui.dart' show Color;

/// Pure-Dart layered 48×64 pixel-art compositor producing `0xAABBGGRR` pixels
/// for `PixelView` with O(1) palette swaps and Porter-Duff alpha-over blending.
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
              0.75 * math.max(1.0, bodyFrame.headRadiusPx))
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

    // 6. Face gear (beard, then mustache over it) in the hair colour, then
    // glasses, both hidden when facing away.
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
      for (final g in glasses) {
        _compositeGearOnHead(
          dst,
          w,
          h,
          g,
          bodyFrame,
          direction,
          palette: g.palette,
        );
      }
    }

    // 7. Hats and the cap on top, in the accent colour.
    for (final g in hats) {
      _compositeGearOnHead(
        dst,
        w,
        h,
        g,
        bodyFrame,
        direction,
        palette: swapPalette(g.palette, accentRamp: accentRamp),
        dyOffset: g.id == _capId ? -2.0 : 0.0,
      );
    }

    // 8. Hand gear in front of the body in every view but the left.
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
    final hairMinDstY = hats.isNotEmpty
        ? capCrownClipY(bodyFrame, cellHeight: h)
        : 0;

    final isAngled = pack.isAngled;
    final hairDyOffset = isAngled ? -0.58 * bodyFrame.headRadiusPx : -1.0;
    final glassesScale = isAngled ? 0.74 : 1.0;
    final glassesDyOffset = isAngled ? 0.18 * bodyFrame.headRadiusPx : 0.0;
    final capDyOffset = isAngled ? -0.58 * bodyFrame.headRadiusPx : -2.0;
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

    // 6. Face gear & glasses, hidden when rear-facing.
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
      for (final g in glasses) {
        _compositeGearOnHead8(
          dst,
          w,
          h,
          g,
          bodyFrame,
          direction,
          palette: g.palette,
          dyOffset: glassesDyOffset,
          scaleMultiplier: glassesScale,
          skipOutlineIndex: isAngled,
        );
      }
    }

    // 7. Hats and the cap on top, in the accent colour.
    for (final g in hats) {
      _compositeGearOnHead8(
        dst,
        w,
        h,
        g,
        bodyFrame,
        direction,
        palette: swapPalette(g.palette, accentRamp: accentRamp),
        dyOffset: g.id == _capId ? capDyOffset : hatDyOffset,
      );
    }

    // 8. Hand gear in front of the body when not on the far left side.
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

  static void _compositeGearOnHead8(
    Uint32List dst,
    int w,
    int h,
    CreatorGearAsset gear,
    CreatorSpriteCell bodyFrame,
    CharacterDirection8 direction, {
    required Uint32List palette,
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
      targetX: bodyFrame.headX,
      targetY: bodyFrame.headY + dyOffset,
      sourceX: srcHeadX,
      sourceY: srcHeadY,
      scale: scale,
      minDstY: minDstY,
      skipOutlineIndex: skipOutlineIndex,
    );
  }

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
  }) {
    for (var py = math.max(0, minDstY); py < h; py++) {
      final sy = ((py - targetY) / scale + sourceY).round();
      if (sy < 0 || sy >= h) continue;
      final srcRow = sy * w;
      final dstRow = py * w;
      for (var px = 0; px < w; px++) {
        final sx = ((px - targetX) / scale + sourceX).round();
        if (sx < 0 || sx >= w) continue;
        final idx = srcIndices[srcRow + sx];
        if (idx == 0 ||
            (skipOutlineIndex && idx == 1) ||
            idx >= srcPalette.length) {
          continue;
        }
        _blendOver(dst, dstRow + px, srcPalette[idx]);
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
      _blendOver(dst, i, srcPalette[idx]);
    }
  }

  static void _blendOver(Uint32List dst, int dstIndex, int srcColor) {
    final sa = (srcColor >>> 24) & 0xFF;
    if (sa == 0) return;
    if (sa == 255) {
      dst[dstIndex] = srcColor;
      return;
    }
    final dstColor = dst[dstIndex];
    final da = (dstColor >>> 24) & 0xFF;
    if (da == 0) {
      dst[dstIndex] = srcColor;
      return;
    }

    final sr = srcColor & 0xFF;
    final sg = (srcColor >>> 8) & 0xFF;
    final sb = (srcColor >>> 16) & 0xFF;
    final dr = dstColor & 0xFF;
    final dg = (dstColor >>> 8) & 0xFF;
    final db = (dstColor >>> 16) & 0xFF;

    final invA = 255 - sa;
    final dstWeight = (da * invA + 127) ~/ 255;
    final outA = (sa + dstWeight).clamp(0, 255);
    if (outA == 0) {
      dst[dstIndex] = 0;
      return;
    }

    final outR = ((sr * sa + dr * dstWeight) ~/ outA).clamp(0, 255);
    final outG = ((sg * sa + dg * dstWeight) ~/ outA).clamp(0, 255);
    final outB = ((sb * sa + db * dstWeight) ~/ outA).clamp(0, 255);
    dst[dstIndex] = (outA << 24) | (outB << 16) | (outG << 8) | outR;
  }
}
