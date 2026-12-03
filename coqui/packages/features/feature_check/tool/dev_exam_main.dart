// The dev entry for the A1 stage exam: feature_check alone, on the fakes.
//   flutter run -d chrome -t tool/dev_exam_main.dart        (in this package)
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_check/feature_check.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_stage_exam.dart';

void main() {
  runApp(
    FeatureDevApp(
      module: CheckModule(
        stageExams: {CheckLevel.a1: buildFakeStageExam()},
        imageProvider: (url) => MemoryImage(_blank),
      ),
      services: fakeServices(),
      route: const StageExamRoute(CheckLevel.a1),
    ),
  );
}

// A 1 x 1 transparent picture, so the fake exam's pictures load offline.
final _blank = Uint8List.fromList(const [
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
  0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65, 84,
  120, 156, 99, 0, 1, 0, 0, 5, 0, 1, 13, 10, 45, 180, 0, 0, 0, 0, 73, 69, 78,
  68, 174, 66, 96, 130,
]);
