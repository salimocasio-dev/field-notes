import 'package:coqui_content/src/town_pack/town_pack_models.dart'
    show TownPackValidationIssue;

/// Room lists merged by id across layers, with ids unique within each layer.
const roomSublistFields = {
  'touchAreas',
  'signAnchors',
  'dynamicOverlays',
  'doorways',
};

void checkRoomSublistUniqueIds(
  Map<String, Object?> roomMap,
  String roomPath,
  List<TownPackValidationIssue> issues,
) {
  for (final field in roomSublistFields) {
    final rawList = roomMap[field];
    if (rawList == null) continue;
    if (rawList is! List) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: '$roomPath.$field',
          message: 'Room "$field" must be a JSON array.',
        ),
      );
      continue;
    }
    final seen = <String>{};
    for (var i = 0; i < rawList.length; i++) {
      final elem = rawList[i];
      if (elem is! Map) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: '$roomPath.$field[$i]',
            message: 'Element must be a JSON object.',
          ),
        );
        continue;
      }
      final id = elem['id'];
      if (id is! String || id.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: '$roomPath.$field[$i].id',
            message: 'Entry in "$field" must have a non-empty string id.',
          ),
        );
        continue;
      }
      if (!seen.add(id)) {
        issues.add(
          TownPackValidationIssue(
            code: 'duplicate_id',
            path: '$roomPath.$field[$i].id',
            message: 'Duplicate id "$id" in room "$field".',
          ),
        );
      }
    }
  }
}
