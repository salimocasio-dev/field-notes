import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/src/ui/exam_common.dart';
import 'package:feature_check/src/ui/level_check_flow.dart';
import 'package:feature_check/src/ui/stage_exam_flow.dart';
import 'package:material_ui/material_ui.dart';

/// Feature module for the SIELE Global level check and DELE stage exams.
///
/// A stage exam's pictures (`word_assets/…`) are files of the site. Nothing in
/// `Services` says where from, so [imageUrl] turns a picture path into an
/// address (default: the old site's relative path with its `?v=39`) and
/// [imageProvider] loads it (default: over the network), as `ReviewModule` has
/// them.
class CheckModule implements FeatureModule {
  const CheckModule({
    this.levelCheck,
    this.soundTestClipId,
    this.stageExams = const {},
    this.stageExamSoundTestClipId,
    this.imageUrl = defaultCheckImageUrl,
    this.imageProvider = networkCheckImage,
  });

  final CheckTest? levelCheck;
  final String? soundTestClipId;

  /// The stage exam of each stage (the A1 exam opens A2).
  final Map<CheckLevel, CheckTest> stageExams;
  final String? stageExamSoundTestClipId;
  final String Function(String path) imageUrl;
  final ImageProvider Function(String url) imageProvider;

  @override
  String get id => 'check';

  @override
  FeatureTab? tab(Services s) => null;

  @override
  Widget? screenFor(AppRoute route, Services s) => switch (route) {
    LevelCheckRoute() => LevelCheckFlow(
      services: s,
      test: levelCheck,
      soundTestClipId: soundTestClipId,
    ),
    StageExamRoute(:final stage) => StageExamFlow(
      services: s,
      stage: stage,
      test: stageExams[stage],
      soundTestClipId: stageExamSoundTestClipId,
      imageUrl: imageUrl,
      imageProvider: imageProvider,
    ),
    _ => null,
  };
}
