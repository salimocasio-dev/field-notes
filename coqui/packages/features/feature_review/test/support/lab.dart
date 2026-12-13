import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fixture_catalog.dart';

const int kDay = 86400000;

Map<String, dynamic> skillJson({
  int etapa = 0,
  num gap = 0,
  num due = 0,
  int aparcada = 0,
}) => {
  'etapa': etapa,
  'paso': 1,
  'seguidas': 0,
  'fallos': 0,
  'gap': gap,
  'due': due,
  'aciertos': <int>[],
  'ultima': 0,
  'aparcada': aparcada,
  'marca': 0,
  'n': 0,
  'bien': 0,
};

final FixtureCatalog course = FixtureCatalog();

/// The words that have a pair, in file order (repaso_check.py: pair_words).
List<String> pairWords() {
  final out = <String>[];
  for (final p in course.pairs) {
    if (!out.contains(p.word)) out.add(p.word);
  }
  return out;
}

void setPhone(WidgetTester t, double w, double h, double dpr) {
  t.view.devicePixelRatio = dpr;
  t.view.physicalSize = Size(w * dpr, h * dpr);
  addTearDown(t.view.reset);
}

double luminance(Color c) {
  double f(double v) =>
      v <= .03928 ? v / 12.92 : math.pow((v + .055) / 1.055, 2.4).toDouble();
  return .2126 * f(c.r) + .7152 * f(c.g) + .0722 * f(c.b);
}

double contrast(Color a, Color b) {
  final x = luminance(a);
  final y = luminance(b);
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}
