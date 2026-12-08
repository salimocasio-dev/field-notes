import 'package:coqui_contracts/src/json.dart';
import 'package:coqui_contracts/src/town/town_enums.dart';
import 'package:coqui_contracts/src/town/town_codec.dart';

/// A street-graph node in [TownLayout].
final class TownNode {
  const TownNode({required this.id, required this.x, required this.y});

  factory TownNode.fromJson(Map<String, dynamic> j) => TownNode(
    id: j['id'] as String,
    x: jsonDouble(j['x']),
    y: jsonDouble(j['y']),
  );

  final String id;
  final double x;
  final double y;

  Map<String, dynamic> toJson() => {
    'id': id,
    'x': jsonNumber(x),
    'y': jsonNumber(y),
  };

  @override
  bool operator ==(Object other) =>
      other is TownNode && other.id == id && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(TownNode, id, x, y);

  @override
  String toString() => 'TownNode($id, $x, $y)';
}

/// A street edge connecting two [TownNode]s in [TownLayout].
final class TownStreet {
  TownStreet({
    required this.id,
    required this.fromNodeId,
    required this.toNodeId,
    List<TownPoint> waypoints = const [],
  }) : waypoints = List.unmodifiable(waypoints);

  factory TownStreet.fromJson(Map<String, dynamic> j) => TownStreet(
    id: j['id'] as String,
    fromNodeId: j['fromNodeId'] as String,
    toNodeId: j['toNodeId'] as String,
    waypoints: townPointListFromJson(j['waypoints']),
  );

  final String id;
  final String fromNodeId;
  final String toNodeId;
  final List<TownPoint> waypoints;

  Map<String, dynamic> toJson() => {
    'id': id,
    'fromNodeId': fromNodeId,
    'toNodeId': toNodeId,
    'waypoints': [for (final p in waypoints) townPointToJson(p)],
  };

  @override
  bool operator ==(Object other) =>
      other is TownStreet &&
      other.id == id &&
      other.fromNodeId == fromNodeId &&
      other.toNodeId == toNodeId &&
      townDeepEq.equals(other.waypoints, waypoints);

  @override
  int get hashCode => Object.hash(
    TownStreet,
    id,
    fromNodeId,
    toNodeId,
    townDeepEq.hash(waypoints),
  );

  @override
  String toString() => 'TownStreet($id: $fromNodeId -> $toNodeId)';
}

/// A building entry on the Town street graph.
final class TownBuilding {
  TownBuilding({
    required this.id,
    required this.nodeId,
    this.lockedUntilLevel = CefrLevel.a1,
    List<String> unlockWords = const [],
    required this.entryRoomId,
    this.primaryArea,
  }) : unlockWords = List.unmodifiable(unlockWords);

  factory TownBuilding.fromJson(Map<String, dynamic> j) => TownBuilding(
    id: j['id'] as String,
    nodeId: j['nodeId'] as String,
    lockedUntilLevel: townEnumByName(
      CefrLevel.values,
      j['lockedUntilLevel'],
      orElse: CefrLevel.a1,
    ),
    unlockWords: jsonStrings(j['unlockWords']),
    entryRoomId: j['entryRoomId'] as String,
    primaryArea: j['primaryArea'] == null
        ? null
        : townEnumByName(NeedArea.values, j['primaryArea']),
  );

  final String id;
  final String nodeId;
  final CefrLevel lockedUntilLevel;
  final List<String> unlockWords;
  final String entryRoomId;
  final NeedArea? primaryArea;

  Map<String, dynamic> toJson() => {
    'id': id,
    'nodeId': nodeId,
    'lockedUntilLevel': lockedUntilLevel.name,
    'unlockWords': [...unlockWords],
    'entryRoomId': entryRoomId,
    if (primaryArea != null) 'primaryArea': primaryArea!.name,
  };

  @override
  bool operator ==(Object other) =>
      other is TownBuilding &&
      other.id == id &&
      other.nodeId == nodeId &&
      other.lockedUntilLevel == lockedUntilLevel &&
      townStringListEq.equals(other.unlockWords, unlockWords) &&
      other.entryRoomId == entryRoomId &&
      other.primaryArea == primaryArea;

  @override
  int get hashCode => Object.hash(
    TownBuilding,
    id,
    nodeId,
    lockedUntilLevel,
    townStringListEq.hash(unlockWords),
    entryRoomId,
    primaryArea,
  );

  @override
  String toString() => 'TownBuilding($id, node: $nodeId, room: $entryRoomId)';
}

/// Coherent small-town street graph with nodes, streets, and buildings.
final class TownLayout {
  TownLayout({
    List<TownNode> nodes = const [],
    List<TownStreet> streets = const [],
    List<TownBuilding> buildings = const [],
  }) : nodes = List.unmodifiable(nodes),
       streets = List.unmodifiable(streets),
       buildings = List.unmodifiable(buildings);

  factory TownLayout.fromJson(Map<String, dynamic> j) => TownLayout(
    nodes: [
      for (final n in (j['nodes'] as List?) ?? const [])
        TownNode.fromJson(jsonMap(n)),
    ],
    streets: [
      for (final s in (j['streets'] as List?) ?? const [])
        TownStreet.fromJson(jsonMap(s)),
    ],
    buildings: [
      for (final b in (j['buildings'] as List?) ?? const [])
        TownBuilding.fromJson(jsonMap(b)),
    ],
  );

  final List<TownNode> nodes;
  final List<TownStreet> streets;
  final List<TownBuilding> buildings;

  /// Looks up a node by [id], or returns `null` if absent.
  TownNode? nodeById(String id) {
    for (final n in nodes) {
      if (n.id == id) return n;
    }
    return null;
  }

  /// Looks up a building by [id], or returns `null` if absent.
  TownBuilding? buildingById(String id) {
    for (final b in buildings) {
      if (b.id == id) return b;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'nodes': [for (final n in nodes) n.toJson()],
    'streets': [for (final s in streets) s.toJson()],
    'buildings': [for (final b in buildings) b.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is TownLayout &&
      townDeepEq.equals(other.nodes, nodes) &&
      townDeepEq.equals(other.streets, streets) &&
      townDeepEq.equals(other.buildings, buildings);

  @override
  int get hashCode => Object.hash(
    TownLayout,
    townDeepEq.hash(nodes),
    townDeepEq.hash(streets),
    townDeepEq.hash(buildings),
  );

  @override
  String toString() =>
      'TownLayout(nodes: ${nodes.length}, streets: ${streets.length}, buildings: ${buildings.length})';
}

/// An interactive touch hitbox inside a [TownRoomLayout].
final class TownTouchArea {
  const TownTouchArea({
    required this.id,
    this.itemId,
    this.propId,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
  });

  factory TownTouchArea.fromJson(Map<String, dynamic> j) => TownTouchArea(
    id: j['id'] as String,
    itemId: j['itemId'] as String?,
    propId: j['propId'] as String?,
    x: jsonDouble(j['x']),
    y: jsonDouble(j['y']),
    w: jsonDouble(j['w']),
    h: jsonDouble(j['h']),
  );

  final String id;
  final String? itemId;

  /// The 3D prop model this hitbox stands on (for example `prop_mailbox`),
  /// or null when the room JSON names none.
  final String? propId;
  final double x;
  final double y;
  final double w;
  final double h;

  Map<String, dynamic> toJson() => {
    'id': id,
    if (itemId != null) 'itemId': itemId,
    if (propId != null) 'propId': propId,
    'x': jsonNumber(x),
    'y': jsonNumber(y),
    'w': jsonNumber(w),
    'h': jsonNumber(h),
  };

  @override
  bool operator ==(Object other) =>
      other is TownTouchArea &&
      other.id == id &&
      other.itemId == itemId &&
      other.propId == propId &&
      other.x == x &&
      other.y == y &&
      other.w == w &&
      other.h == h;

  @override
  int get hashCode =>
      Object.hash(TownTouchArea, id, itemId, propId, x, y, w, h);

  @override
  String toString() =>
      'TownTouchArea($id, item: $itemId${propId == null ? '' : ', prop: $propId'})';
}

/// A doorway hitbox inside a [TownRoomLayout], in picture space.
///
/// [labelKey] is a key in the pack's signs.
final class TownRoomDoorway {
  TownRoomDoorway({
    required this.id,
    required this.targetKind,
    this.targetRoomId,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.direction,
    this.labelKey,
  }) {
    switch (targetKind) {
      case TownDoorwayTargetKind.room:
        if (targetRoomId == null || targetRoomId!.trim().isEmpty) {
          throw ArgumentError.value(
            targetRoomId,
            'targetRoomId',
            'A room doorway needs a non-blank targetRoomId',
          );
        }
      case TownDoorwayTargetKind.townMap:
        if (targetRoomId != null) {
          throw ArgumentError.value(
            targetRoomId,
            'targetRoomId',
            'A townMap doorway must not have a targetRoomId',
          );
        }
    }
  }

  factory TownRoomDoorway.fromJson(Map<String, dynamic> j) => TownRoomDoorway(
    id: j['id'] as String,
    targetKind: townEnumByName(TownDoorwayTargetKind.values, j['targetKind']),
    targetRoomId: j['targetRoomId'] as String?,
    x: jsonDouble(j['x']),
    y: jsonDouble(j['y']),
    w: jsonDouble(j['w']),
    h: jsonDouble(j['h']),
    direction: townEnumByName(TownDoorwayDirection.values, j['direction']),
    labelKey: j['labelKey'] as String?,
  );

  final String id;
  final TownDoorwayTargetKind targetKind;
  final String? targetRoomId;
  final double x;
  final double y;
  final double w;
  final double h;
  final TownDoorwayDirection direction;
  final String? labelKey;

  Map<String, dynamic> toJson() => {
    'id': id,
    'targetKind': targetKind.name,
    if (targetRoomId != null) 'targetRoomId': targetRoomId,
    'x': jsonNumber(x),
    'y': jsonNumber(y),
    'w': jsonNumber(w),
    'h': jsonNumber(h),
    'direction': direction.name,
    if (labelKey != null) 'labelKey': labelKey,
  };

  @override
  bool operator ==(Object other) =>
      other is TownRoomDoorway &&
      other.id == id &&
      other.targetKind == targetKind &&
      other.targetRoomId == targetRoomId &&
      other.x == x &&
      other.y == y &&
      other.w == w &&
      other.h == h &&
      other.direction == direction &&
      other.labelKey == labelKey;

  @override
  int get hashCode => Object.hash(
    TownRoomDoorway,
    id,
    targetKind,
    targetRoomId,
    x,
    y,
    w,
    h,
    direction,
    labelKey,
  );

  @override
  String toString() =>
      'TownRoomDoorway($id, ${targetKind.name}: $targetRoomId, ${direction.name})';
}

/// An in-world readable sign anchor inside a [TownRoomLayout].
final class TownSignAnchor {
  const TownSignAnchor({
    required this.id,
    required this.textKey,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
  });

  factory TownSignAnchor.fromJson(Map<String, dynamic> j) => TownSignAnchor(
    id: j['id'] as String,
    textKey: j['textKey'] as String,
    x: jsonDouble(j['x']),
    y: jsonDouble(j['y']),
    w: jsonDouble(j['w']),
    h: jsonDouble(j['h']),
  );

  final String id;
  final String textKey;
  final double x;
  final double y;
  final double w;
  final double h;

  Map<String, dynamic> toJson() => {
    'id': id,
    'textKey': textKey,
    'x': jsonNumber(x),
    'y': jsonNumber(y),
    'w': jsonNumber(w),
    'h': jsonNumber(h),
  };

  @override
  bool operator ==(Object other) =>
      other is TownSignAnchor &&
      other.id == id &&
      other.textKey == textKey &&
      other.x == x &&
      other.y == y &&
      other.w == w &&
      other.h == h;

  @override
  int get hashCode => Object.hash(TownSignAnchor, id, textKey, x, y, w, h);

  @override
  String toString() => 'TownSignAnchor($id, key: $textKey)';
}

/// A state-driven visual overlay placement inside a [TownRoomLayout].
final class TownOverlaySpec {
  const TownOverlaySpec({
    required this.id,
    required this.kind,
    required this.stateFlag,
    required this.x,
    required this.y,
  });

  factory TownOverlaySpec.fromJson(Map<String, dynamic> j) => TownOverlaySpec(
    id: j['id'] as String,
    kind: j['kind'] as String,
    stateFlag: j['stateFlag'] as String,
    x: jsonDouble(j['x']),
    y: jsonDouble(j['y']),
  );

  final String id;
  final String kind;
  final String stateFlag;
  final double x;
  final double y;

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'stateFlag': stateFlag,
    'x': jsonNumber(x),
    'y': jsonNumber(y),
  };

  @override
  bool operator ==(Object other) =>
      other is TownOverlaySpec &&
      other.id == id &&
      other.kind == kind &&
      other.stateFlag == stateFlag &&
      other.x == x &&
      other.y == y;

  @override
  int get hashCode => Object.hash(TownOverlaySpec, id, kind, stateFlag, x, y);

  @override
  String toString() => 'TownOverlaySpec($id, $kind, flag: $stateFlag)';
}

/// Data-driven room layout (interior or exterior) for a Town building.
final class TownRoomLayout {
  TownRoomLayout({
    required this.id,
    required this.buildingId,
    required this.level,
    required this.sizeW,
    required this.sizeH,
    Map<String, TownPoint> spots = const {},
    List<TownTouchArea> touchAreas = const [],
    List<TownSignAnchor> signAnchors = const [],
    List<TownPoint> walkablePolygon = const [],
    List<TownOverlaySpec> dynamicOverlays = const [],
    List<TownRoomDoorway> doorways = const [],
  }) : spots = Map.unmodifiable(spots),
       touchAreas = List.unmodifiable(touchAreas),
       signAnchors = List.unmodifiable(signAnchors),
       walkablePolygon = List.unmodifiable(walkablePolygon),
       dynamicOverlays = List.unmodifiable(dynamicOverlays),
       doorways = List.unmodifiable(doorways);

  factory TownRoomLayout.fromJson(Map<String, dynamic> j) => TownRoomLayout(
    id: j['id'] as String,
    buildingId: j['buildingId'] as String,
    level: townEnumByName(CefrLevel.values, j['level']),
    sizeW: jsonInt(j['sizeW']),
    sizeH: jsonInt(j['sizeH']),
    spots: {
      for (final e in jsonMap(j['spots']).entries)
        e.key: townPointFromJson(e.value),
    },
    touchAreas: [
      for (final a in (j['touchAreas'] as List?) ?? const [])
        TownTouchArea.fromJson(jsonMap(a)),
    ],
    signAnchors: [
      for (final s in (j['signAnchors'] as List?) ?? const [])
        TownSignAnchor.fromJson(jsonMap(s)),
    ],
    walkablePolygon: townPointListFromJson(j['walkablePolygon']),
    dynamicOverlays: [
      for (final o in (j['dynamicOverlays'] as List?) ?? const [])
        TownOverlaySpec.fromJson(jsonMap(o)),
    ],
    doorways: [
      for (final d in (j['doorways'] as List?) ?? const [])
        TownRoomDoorway.fromJson(jsonMap(d)),
    ],
  );

  final String id;
  final String buildingId;
  final CefrLevel level;
  final int sizeW;
  final int sizeH;
  final Map<String, TownPoint> spots;
  final List<TownTouchArea> touchAreas;
  final List<TownSignAnchor> signAnchors;
  final List<TownPoint> walkablePolygon;
  final List<TownOverlaySpec> dynamicOverlays;

  /// The doorways out of this room. Empty for rooms without any.
  final List<TownRoomDoorway> doorways;

  Map<String, dynamic> toJson() => {
    'id': id,
    'buildingId': buildingId,
    'level': level.name,
    'sizeW': sizeW,
    'sizeH': sizeH,
    'spots': {for (final e in spots.entries) e.key: townPointToJson(e.value)},
    'touchAreas': [for (final a in touchAreas) a.toJson()],
    'signAnchors': [for (final s in signAnchors) s.toJson()],
    'walkablePolygon': [for (final p in walkablePolygon) townPointToJson(p)],
    'dynamicOverlays': [for (final o in dynamicOverlays) o.toJson()],
    if (doorways.isNotEmpty) 'doorways': [for (final d in doorways) d.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is TownRoomLayout &&
      other.id == id &&
      other.buildingId == buildingId &&
      other.level == level &&
      other.sizeW == sizeW &&
      other.sizeH == sizeH &&
      townPointMapEq.equals(other.spots, spots) &&
      townDeepEq.equals(other.touchAreas, touchAreas) &&
      townDeepEq.equals(other.signAnchors, signAnchors) &&
      townDeepEq.equals(other.walkablePolygon, walkablePolygon) &&
      townDeepEq.equals(other.dynamicOverlays, dynamicOverlays) &&
      townDeepEq.equals(other.doorways, doorways);

  @override
  int get hashCode => Object.hash(
    TownRoomLayout,
    id,
    buildingId,
    level,
    sizeW,
    sizeH,
    townPointMapEq.hash(spots),
    townDeepEq.hash(touchAreas),
    townDeepEq.hash(signAnchors),
    townDeepEq.hash(walkablePolygon),
    townDeepEq.hash(dynamicOverlays),
    townDeepEq.hash(doorways),
  );

  @override
  String toString() =>
      'TownRoomLayout($id, building: $buildingId, ${sizeW}x$sizeH)';
}
