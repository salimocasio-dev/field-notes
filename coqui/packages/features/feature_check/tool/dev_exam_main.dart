// The dev entry for the A1 stage exam: feature_check alone, on the fakes.
//   flutter run -d chrome -t tool/dev_exam_main.dart        (in this package)
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_check/feature_check.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_stage_exam.dart';

void main() {
  runApp(
    FeatureDevApp(
      module: CheckModule(stageExams: {CheckLevel.a1: buildFakeStageExam()}),
      services: fakeServices(),
      route: const StageExamRoute(CheckLevel.a1),
    ),
  );
}
