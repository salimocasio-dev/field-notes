import 'package:coqui_content/src/town_pack/town_pack_models.dart'
    show TownPackValidationIssue;
import 'package:coqui_contracts/coqui_contracts.dart';

Map<String, Object?> stringKeyMap(Map<Object?, Object?> source) => {
  for (final entry in source.entries) entry.key.toString(): entry.value,
};

List<String> validateNonEmptyStringList(
  Object? raw, {
  required String path,
  required String code,
  required List<TownPackValidationIssue> issues,
}) {
  if (raw == null) return const [];
  if (raw is! List) {
    issues.add(
      TownPackValidationIssue(
        code: code,
        path: path,
        message: '"$path" must be a JSON array.',
      ),
    );
    return const [];
  }
  final result = <String>[];
  for (var i = 0; i < raw.length; i++) {
    final elem = raw[i];
    if (elem is! String || elem.trim().isEmpty) {
      issues.add(
        TownPackValidationIssue(
          code: code,
          path: '$path[$i]',
          message: '"$path[$i]" must be a non-empty string.',
        ),
      );
    } else {
      result.add(elem);
    }
  }
  return result;
}

T? parseEnum<T extends Enum>(List<T> values, Object? raw) {
  if (raw is! String) return null;
  for (final value in values) {
    if (value.name == raw) return value;
  }
  return null;
}

double? readFiniteDouble(Object? raw) =>
    raw is num && raw.isFinite ? raw.toDouble() : null;

TownPoint? readPoint(Object? raw) {
  if (raw is! Map) return null;
  final x = readFiniteDouble(raw['x']);
  final y = readFiniteDouble(raw['y']);
  if (x == null || y == null) return null;
  return (x: x, y: y);
}
