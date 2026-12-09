import 'dart:convert';

/// Decodes a backup payload and checks the fields common to both stores.
/// Omitted fields keep the defaults supplied by the store when loading.
Map<String, dynamic> decodeProgressFile(
  String text, {
  List<String> objects = const [],
  List<String> arrays = const [],
}) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    throw const FormatException('Progress file contains invalid JSON.');
  }
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Progress file must be a JSON object.');
  }
  for (final key in ['dias', ...objects]) {
    if (decoded.containsKey(key) && decoded[key] is! Map) {
      throw FormatException('$key must be an object.');
    }
  }
  for (final key in arrays) {
    if (decoded.containsKey(key) && decoded[key] is! List) {
      throw FormatException('$key must be an array.');
    }
  }
  for (final key in const ['minutos', 'v']) {
    if (decoded.containsKey(key) && !isFiniteProgressNumber(decoded[key])) {
      throw FormatException('$key must be a finite number.');
    }
  }
  return decoded;
}

Map<String, dynamic> decodeLanguageProgressFile(String text) {
  final decoded = decodeProgressFile(
    text,
    objects: const [
      'palabras',
      'cuentos',
      'ajustes',
      'nivel',
      'checks',
      'llamadas',
      'leidos',
      'oidos',
    ],
    arrays: const ['addedWords', 'extra'],
  );
  final words = decoded['palabras'];
  if (words is Map &&
      words.values.any((word) => word is! Map || word['w'] is! String)) {
    throw const FormatException(
      'Each palabras entry must be an object with a string w.',
    );
  }
  return decoded;
}

bool isFiniteProgressNumber(Object? value) => value is num && value.isFinite;

String? checkProgressFile(void Function() validate) {
  try {
    validate();
    return null;
  } on FormatException catch (error) {
    return error.message;
  }
}
