import 'package:coqui_content/src/town_pack/town_pack_json.dart'
    show parseEnum, readFiniteDouble, readPoint, stringKeyMap;
import 'package:coqui_content/src/town_pack/town_pack_models.dart'
    show TownPackValidationIssue;
import 'package:coqui_contracts/coqui_contracts.dart';

Map<String, TownRoomLayout> validateRooms(
  Map<String, Map<String, Object?>> rawRooms, {
  required Set<String> buildingIds,
  required Set<String> itemIds,
  required Map<String, String> signs,
  required List<TownPackValidationIssue> issues,
}) {
  final result = <String, TownRoomLayout>{};
  if (rawRooms.isEmpty) {
    issues.add(
      const TownPackValidationIssue(
        code: 'invalid_room_layout',
        path: 'rooms',
        message: 'Town pack must contain at least one room.',
      ),
    );
    return result;
  }

  final roomIds = rawRooms.keys.toSet();
  for (final entry in rawRooms.entries) {
    final id = entry.key;
    final raw = entry.value;
    final path = 'rooms.$id';
    final issueCountBefore = issues.length;

    if (id.trim().isEmpty) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: '$path.id',
          message: 'Room id must be non-empty.',
        ),
      );
    }

    final buildingId = raw['buildingId'];
    if (buildingId is! String ||
        buildingId.trim().isEmpty ||
        !buildingIds.contains(buildingId)) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: '$path.buildingId',
          message:
              'Room "$id" references unknown or empty buildingId "$buildingId".',
        ),
      );
    }

    final level = parseEnum(CefrLevel.values, raw['level']);
    if (level == null) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: '$path.level',
          message: 'Room "$id" has missing or invalid level "${raw['level']}".',
        ),
      );
    }

    final rawW = raw['sizeW'];
    final rawH = raw['sizeH'];
    final sizeW = rawW is int && rawW > 0 ? rawW : null;
    final sizeH = rawH is int && rawH > 0 ? rawH : null;
    if (sizeW == null || sizeH == null) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: path,
          message: 'Room "$id" must have positive integer sizeW and sizeH.',
        ),
      );
    }

    final polygon = _validateWalkablePolygon(
      raw['walkablePolygon'],
      roomId: id,
      path: '$path.walkablePolygon',
      sizeW: sizeW,
      sizeH: sizeH,
      issues: issues,
    );

    final touchAreas = _validateTouchAreas(
      raw['touchAreas'],
      roomId: id,
      path: '$path.touchAreas',
      sizeW: sizeW,
      sizeH: sizeH,
      itemIds: itemIds,
      issues: issues,
    );

    final signAnchors = _validateSignAnchors(
      raw['signAnchors'],
      roomId: id,
      path: '$path.signAnchors',
      sizeW: sizeW,
      sizeH: sizeH,
      signs: signs,
      issues: issues,
    );

    final spots = _validateSpots(
      raw['spots'],
      roomId: id,
      path: '$path.spots',
      sizeW: sizeW,
      sizeH: sizeH,
      issues: issues,
    );

    final dynamicOverlays = _validateDynamicOverlays(
      raw['dynamicOverlays'],
      roomId: id,
      path: '$path.dynamicOverlays',
      sizeW: sizeW,
      sizeH: sizeH,
      issues: issues,
    );

    final doorways = _validateDoorways(
      raw['doorways'],
      path: '$path.doorways',
      sizeW: sizeW,
      sizeH: sizeH,
      roomIds: roomIds,
      signs: signs,
      issues: issues,
    );

    if (issues.length == issueCountBefore &&
        buildingId is String &&
        level != null &&
        sizeW != null &&
        sizeH != null) {
      result[id] = TownRoomLayout(
        id: id,
        buildingId: buildingId,
        level: level,
        sizeW: sizeW,
        sizeH: sizeH,
        spots: spots,
        touchAreas: touchAreas,
        signAnchors: signAnchors,
        walkablePolygon: polygon,
        dynamicOverlays: dynamicOverlays,
        doorways: doorways,
      );
    }
  }

  return result;
}

List<TownRoomDoorway> _validateDoorways(
  Object? rawList, {
  required String path,
  required int? sizeW,
  required int? sizeH,
  required Set<String> roomIds,
  required Map<String, String> signs,
  required List<TownPackValidationIssue> issues,
}) {
  // Each layer already checks the list shape, entry shape and ids.
  if (rawList is! List) return const [];
  final doorways = <TownRoomDoorway>[];
  for (var i = 0; i < rawList.length; i++) {
    final raw = rawList[i];
    if (raw is! Map) continue;
    final doorway = stringKeyMap(raw);
    final doorwayPath = '$path[$i]';
    final issueCountBefore = issues.length;

    final direction = parseEnum(
      TownDoorwayDirection.values,
      doorway['direction'],
    );
    if (direction == null) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: '$doorwayPath.direction',
          message: 'Doorway must have a valid direction.',
        ),
      );
    }

    final targetKind = parseEnum(
      TownDoorwayTargetKind.values,
      doorway['targetKind'],
    );
    final targetRoomId = doorway['targetRoomId'];
    switch (targetKind) {
      case TownDoorwayTargetKind.room:
        if (targetRoomId is! String || !roomIds.contains(targetRoomId)) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_room_layout',
              path: '$doorwayPath.targetRoomId',
              message: 'Room doorway targetRoomId must identify a known room.',
            ),
          );
        }
      case TownDoorwayTargetKind.townMap:
        if (targetRoomId != null) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_room_layout',
              path: '$doorwayPath.targetRoomId',
              message:
                  'Town map doorway must omit targetRoomId or set it to null.',
            ),
          );
        }
      case null:
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: '$doorwayPath.targetKind',
            message: 'Doorway must have a valid targetKind.',
          ),
        );
    }

    final labelKey = doorway['labelKey'];
    if (labelKey != null &&
        (labelKey is! String || !signs.containsKey(labelKey))) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: '$doorwayPath.labelKey',
          message: 'Doorway labelKey must identify a known sign.',
        ),
      );
    }

    final rect = _validateRect(
      doorway,
      path: doorwayPath,
      outOfBoundsCode: 'doorway_out_of_bounds',
      sizeW: sizeW,
      sizeH: sizeH,
      issues: issues,
    );

    final id = doorway['id'];
    if (issues.length == issueCountBefore &&
        id is String &&
        id.trim().isNotEmpty &&
        direction != null &&
        targetKind != null &&
        rect != null) {
      doorways.add(
        TownRoomDoorway(
          id: id,
          targetKind: targetKind,
          targetRoomId: targetRoomId is String ? targetRoomId : null,
          x: rect.x,
          y: rect.y,
          w: rect.w,
          h: rect.h,
          direction: direction,
          labelKey: labelKey is String ? labelKey : null,
        ),
      );
    }
  }
  return doorways;
}

List<TownPoint> _validateWalkablePolygon(
  Object? rawPoly, {
  required String roomId,
  required String path,
  required int? sizeW,
  required int? sizeH,
  required List<TownPackValidationIssue> issues,
}) {
  if (rawPoly is! List || rawPoly.length < 3) {
    issues.add(
      TownPackValidationIssue(
        code: 'empty_walkable_polygon',
        path: path,
        message:
            'Room "$roomId" walkablePolygon must contain at least 3 vertices.',
      ),
    );
    return const [];
  }

  final points = <TownPoint>[];
  var allPointsOk = true;
  for (var i = 0; i < rawPoly.length; i++) {
    final pt = readPoint(rawPoly[i]);
    if (pt == null) {
      allPointsOk = false;
      issues.add(
        TownPackValidationIssue(
          code: 'empty_walkable_polygon',
          path: '$path[$i]',
          message:
              'Room "$roomId" walkablePolygon vertex $i must have finite numeric x and y.',
        ),
      );
      continue;
    }
    if (sizeW != null &&
        sizeH != null &&
        (pt.x < 0 || pt.x > sizeW || pt.y < 0 || pt.y > sizeH)) {
      allPointsOk = false;
      issues.add(
        TownPackValidationIssue(
          code: 'empty_walkable_polygon',
          path: '$path[$i]',
          message:
              'Room "$roomId" walkablePolygon vertex (${pt.x}, ${pt.y}) is outside [0, $sizeW] x [0, $sizeH].',
        ),
      );
      continue;
    }
    points.add(pt);
  }

  if (allPointsOk && points.length >= 3) {
    var twiceArea = 0.0;
    for (var i = 0; i < points.length; i++) {
      final a = points[i];
      final b = points[(i + 1) % points.length];
      twiceArea += a.x * b.y - b.x * a.y;
    }
    if (twiceArea.abs() <= 1e-9) {
      issues.add(
        TownPackValidationIssue(
          code: 'empty_walkable_polygon',
          path: path,
          message: 'Room "$roomId" walkablePolygon has zero/collinear area.',
        ),
      );
    }
  }

  return points;
}

List<TownTouchArea> _validateTouchAreas(
  Object? rawList, {
  required String roomId,
  required String path,
  required int? sizeW,
  required int? sizeH,
  required Set<String> itemIds,
  required List<TownPackValidationIssue> issues,
}) {
  if (rawList == null) return const [];
  if (rawList is! List) {
    issues.add(
      TownPackValidationIssue(
        code: 'invalid_room_layout',
        path: path,
        message: 'Room "$roomId" touchAreas must be a JSON array.',
      ),
    );
    return const [];
  }

  final areas = <TownTouchArea>[];
  final seenIds = <String>{};
  for (var i = 0; i < rawList.length; i++) {
    final rawElem = rawList[i];
    final elemPath = '$path[$i]';
    if (rawElem is! Map) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: elemPath,
          message: 'Touch area must be a JSON object.',
        ),
      );
      continue;
    }
    final map = stringKeyMap(rawElem);
    var ok = true;

    final id = map['id'];
    if (id is! String || id.trim().isEmpty) {
      ok = false;
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: '$elemPath.id',
          message: 'Touch area must have a non-empty string id.',
        ),
      );
    } else if (!seenIds.add(id)) {
      ok = false;
      issues.add(
        TownPackValidationIssue(
          code: 'duplicate_id',
          path: '$elemPath.id',
          message: 'Duplicate touchArea id "$id" in room "$roomId".',
        ),
      );
    }

    String? itemId;
    if (map.containsKey('itemId') && map['itemId'] != null) {
      final rawItemId = map['itemId'];
      if (rawItemId is! String ||
          rawItemId.trim().isEmpty ||
          !itemIds.contains(rawItemId)) {
        ok = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: '$elemPath.itemId',
            message:
                'Touch area in room "$roomId" references unknown itemId "$rawItemId".',
          ),
        );
      } else {
        itemId = rawItemId;
      }
    }

    String? propId;
    final rawPropId = map['propId'];
    if (rawPropId != null) {
      if (rawPropId is! String || rawPropId.trim().isEmpty) {
        ok = false;
        issues.add(
          TownPackValidationIssue(
            code: 'touch_area_bad_prop_id',
            path: '$elemPath.propId',
            message: 'Touch area propId must be a non-empty string.',
          ),
        );
      } else {
        propId = rawPropId;
      }
    }

    final rect = _validateRect(
      map,
      path: elemPath,
      outOfBoundsCode: 'touch_area_out_of_bounds',
      sizeW: sizeW,
      sizeH: sizeH,
      issues: issues,
    );
    if (rect == null) ok = false;

    if (ok && id is String && rect != null) {
      areas.add(
        TownTouchArea(
          id: id,
          itemId: itemId,
          x: rect.x,
          y: rect.y,
          w: rect.w,
          h: rect.h,
          propId: propId,
        ),
      );
    }
  }
  return areas;
}

List<TownSignAnchor> _validateSignAnchors(
  Object? rawList, {
  required String roomId,
  required String path,
  required int? sizeW,
  required int? sizeH,
  required Map<String, String> signs,
  required List<TownPackValidationIssue> issues,
}) {
  if (rawList == null) return const [];
  if (rawList is! List) {
    issues.add(
      TownPackValidationIssue(
        code: 'invalid_room_layout',
        path: path,
        message: 'Room "$roomId" signAnchors must be a JSON array.',
      ),
    );
    return const [];
  }

  final anchors = <TownSignAnchor>[];
  final seenIds = <String>{};
  for (var i = 0; i < rawList.length; i++) {
    final rawElem = rawList[i];
    final elemPath = '$path[$i]';
    if (rawElem is! Map) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: elemPath,
          message: 'Sign anchor must be a JSON object.',
        ),
      );
      continue;
    }
    final map = stringKeyMap(rawElem);
    var ok = true;

    final id = map['id'];
    if (id is! String || id.trim().isEmpty) {
      ok = false;
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: '$elemPath.id',
          message: 'Sign anchor must have a non-empty string id.',
        ),
      );
    } else if (!seenIds.add(id)) {
      ok = false;
      issues.add(
        TownPackValidationIssue(
          code: 'duplicate_id',
          path: '$elemPath.id',
          message: 'Duplicate signAnchor id "$id" in room "$roomId".',
        ),
      );
    }

    final textKey = map['textKey'];
    if (textKey is! String ||
        textKey.trim().isEmpty ||
        (signs[textKey] ?? '').trim().isEmpty) {
      ok = false;
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: '$elemPath.textKey',
          message:
              'Sign anchor in room "$roomId" references missing or empty sign "$textKey".',
        ),
      );
    }

    final rect = _validateRect(
      map,
      path: elemPath,
      outOfBoundsCode: 'sign_anchor_out_of_bounds',
      sizeW: sizeW,
      sizeH: sizeH,
      issues: issues,
    );
    if (rect == null) ok = false;

    if (ok && id is String && textKey is String && rect != null) {
      anchors.add(
        TownSignAnchor(
          id: id,
          textKey: textKey,
          x: rect.x,
          y: rect.y,
          w: rect.w,
          h: rect.h,
        ),
      );
    }
  }
  return anchors;
}

Map<String, TownPoint> _validateSpots(
  Object? rawSpots, {
  required String roomId,
  required String path,
  required int? sizeW,
  required int? sizeH,
  required List<TownPackValidationIssue> issues,
}) {
  if (rawSpots == null) return const {};
  if (rawSpots is! Map) {
    issues.add(
      TownPackValidationIssue(
        code: 'invalid_room_layout',
        path: path,
        message: 'Room "$roomId" spots must be a JSON object.',
      ),
    );
    return const {};
  }

  final spots = <String, TownPoint>{};
  for (final entry in rawSpots.entries) {
    final key = entry.key;
    final spotPath = '$path.$key';
    if (key is! String || key.trim().isEmpty) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: spotPath,
          message: 'Spot key in room "$roomId" must be a non-empty string.',
        ),
      );
      continue;
    }
    final pt = readPoint(entry.value);
    if (pt == null) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: spotPath,
          message:
              'Spot "$key" in room "$roomId" must have finite numeric x and y.',
        ),
      );
      continue;
    }
    if (sizeW != null &&
        sizeH != null &&
        (pt.x < 0 || pt.x > sizeW || pt.y < 0 || pt.y > sizeH)) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: spotPath,
          message:
              'Spot "$key" (${pt.x}, ${pt.y}) in room "$roomId" is outside [0, $sizeW] x [0, $sizeH].',
        ),
      );
      continue;
    }
    spots[key] = pt;
  }
  return spots;
}

List<TownOverlaySpec> _validateDynamicOverlays(
  Object? rawList, {
  required String roomId,
  required String path,
  required int? sizeW,
  required int? sizeH,
  required List<TownPackValidationIssue> issues,
}) {
  if (rawList == null) return const [];
  if (rawList is! List) {
    issues.add(
      TownPackValidationIssue(
        code: 'invalid_room_layout',
        path: path,
        message: 'Room "$roomId" dynamicOverlays must be a JSON array.',
      ),
    );
    return const [];
  }

  final overlays = <TownOverlaySpec>[];
  final seenIds = <String>{};
  for (var i = 0; i < rawList.length; i++) {
    final rawElem = rawList[i];
    final elemPath = '$path[$i]';
    if (rawElem is! Map) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: elemPath,
          message: 'Dynamic overlay must be a JSON object.',
        ),
      );
      continue;
    }
    final map = stringKeyMap(rawElem);
    var ok = true;

    final id = map['id'];
    if (id is! String || id.trim().isEmpty) {
      ok = false;
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: '$elemPath.id',
          message: 'Dynamic overlay must have a non-empty string id.',
        ),
      );
    } else if (!seenIds.add(id)) {
      ok = false;
      issues.add(
        TownPackValidationIssue(
          code: 'duplicate_id',
          path: '$elemPath.id',
          message: 'Duplicate dynamicOverlay id "$id" in room "$roomId".',
        ),
      );
    }

    final kind = map['kind'];
    if (kind is! String || kind.trim().isEmpty) {
      ok = false;
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: '$elemPath.kind',
          message: 'Dynamic overlay must have a non-empty string kind.',
        ),
      );
    }

    final stateFlag = map['stateFlag'];
    if (stateFlag is! String || stateFlag.trim().isEmpty) {
      ok = false;
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: '$elemPath.stateFlag',
          message: 'Dynamic overlay must have a non-empty string stateFlag.',
        ),
      );
    }

    final pt = readPoint(map);
    if (pt == null) {
      ok = false;
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: elemPath,
          message: 'Dynamic overlay must have finite numeric x and y.',
        ),
      );
    } else if (sizeW != null &&
        sizeH != null &&
        (pt.x < 0 || pt.x > sizeW || pt.y < 0 || pt.y > sizeH)) {
      ok = false;
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: elemPath,
          message:
              'Dynamic overlay (${pt.x}, ${pt.y}) in room "$roomId" is outside [0, $sizeW] x [0, $sizeH].',
        ),
      );
    }

    if (ok &&
        id is String &&
        kind is String &&
        stateFlag is String &&
        pt != null) {
      overlays.add(
        TownOverlaySpec(
          id: id,
          kind: kind,
          stateFlag: stateFlag,
          x: pt.x,
          y: pt.y,
        ),
      );
    }
  }
  return overlays;
}

({double x, double y, double w, double h})? _validateRect(
  Map<String, Object?> raw, {
  required String path,
  required String outOfBoundsCode,
  required int? sizeW,
  required int? sizeH,
  required List<TownPackValidationIssue> issues,
}) {
  final x = readFiniteDouble(raw['x']);
  final y = readFiniteDouble(raw['y']);
  final w = readFiniteDouble(raw['w']);
  final h = readFiniteDouble(raw['h']);
  if (x == null || y == null || w == null || h == null) {
    issues.add(
      TownPackValidationIssue(
        code: outOfBoundsCode,
        path: path,
        message: 'Bounds must have finite numeric x, y, w, h.',
      ),
    );
    return null;
  }
  if (w <= 0 || h <= 0 || x < 0 || y < 0) {
    issues.add(
      TownPackValidationIssue(
        code: outOfBoundsCode,
        path: path,
        message:
            'Bounds ($x, $y, $w, $h) must have w > 0, h > 0, x >= 0, y >= 0.',
      ),
    );
    return null;
  }
  if (sizeW != null && sizeH != null && (x + w > sizeW || y + h > sizeH)) {
    issues.add(
      TownPackValidationIssue(
        code: outOfBoundsCode,
        path: path,
        message:
            'Bounds ($x, $y, $w, $h) exceed room dimensions ${sizeW}x$sizeH.',
      ),
    );
    return null;
  }
  return (x: x, y: y, w: w, h: h);
}
