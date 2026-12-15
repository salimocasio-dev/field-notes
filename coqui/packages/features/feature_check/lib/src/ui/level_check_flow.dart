import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/src/logic/check_store.dart';
import 'package:feature_check/src/ui/result_screen.dart';
import 'package:feature_check/src/ui/skill_runner_screen.dart';
import 'package:feature_check/src/ui/speaking_runner_screen.dart';
import 'package:feature_check/src/ui/start_screen.dart';
import 'package:feature_check/src/ui/writing_runner_screen.dart';
import 'package:feature_check/src/wording.dart';
import 'package:material_ui/material_ui.dart';

sealed class _FlowView {
  const _FlowView();
}

final class _StartView extends _FlowView {
  const _StartView();
}

final class _SkillView extends _FlowView {
  const _SkillView(this.skill, {this.soundTestUnlock});
  final CheckSkill skill;
  final Future<bool>? soundTestUnlock;
}

final class _ResultView extends _FlowView {
  const _ResultView();
}

/// Top-level coordinator for the Level check flow: Start -> Skill runner ->
/// Result screen (`Noche-Nivel`, `Noche-Nivel-Lectura`, `Noche-Nivel-Escucha`,
/// `Noche-Nivel-Resultado`).
class LevelCheckFlow extends StatefulWidget {
  const LevelCheckFlow({
    super.key,
    required this.services,
    required this.test,
    this.soundTestClipId,
  });

  final Services services;
  final CheckTest? test;
  final String? soundTestClipId;

  @override
  State<LevelCheckFlow> createState() => _LevelCheckFlowState();
}

class _LevelCheckFlowState extends State<LevelCheckFlow> {
  static const String _storageSpace = 'feature_check';

  late CheckStateStore _store;
  _FlowView _view = const _StartView();
  final Map<CheckSkill, SkillAttemptOutcome> _sessionOutcomes = {};
  bool _retakeMode = false;

  @override
  void initState() {
    super.initState();
    _store = _createStore();
  }

  @override
  void didUpdateWidget(LevelCheckFlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.services, widget.services) ||
        oldWidget.test?.languageCode != widget.test?.languageCode) {
      _store = _createStore();
    }
  }

  CheckStateStore _createStore() {
    final services = widget.services;
    final course = services.course;
    return CheckStateStore(
      progress: services.progress,
      fallbackStorage: services.storage(_storageSpace),
      course: widget.test?.languageCode == course.language.code ? course : null,
      townPack: services.townPack,
      rng: services.rng,
    );
  }

  void _openSkill(CheckSkill skill) {
    final test = widget.test;
    final clipId = widget.soundTestClipId;
    Future<bool>? soundTestUnlock;
    if (skill == CheckSkill.speaking &&
        clipId != null &&
        clipId.isNotEmpty &&
        test != null) {
      final paper = test.paperFor(skill);
      if (paper != null &&
          paper.tasks.isNotEmpty &&
          !canResumeSpeaking(_store.inProgressFor(skill), test, paper)) {
        // Web audio needs to be unlocked within the tap that opens Speaking.
        soundTestUnlock = unlockSpeakingSoundTest(widget.services.clips);
      }
    }
    setState(() {
      _view = _SkillView(skill, soundTestUnlock: soundTestUnlock);
    });
  }

  void _openStart({bool retake = false}) {
    setState(() {
      _retakeMode = retake;
      _view = const _StartView();
    });
  }

  void _openResults() {
    setState(() {
      _view = const _ResultView();
    });
  }

  @override
  Widget build(BuildContext context) {
    final test = widget.test;
    if (test == null) {
      return CheckUnavailableScreen(onBack: widget.services.nav.back);
    }

    final languageName = widget.services.course.language.englishName;

    return switch (_view) {
      _StartView() => LevelCheckStartScreen(
        test: test,
        languageName: languageName,
        store: _store,
        retakeMode: _retakeMode,
        onBack: widget.services.nav.back,
        onStartSkill: _openSkill,
        onOpenResults: _openResults,
      ),
      _SkillView(:final skill, :final soundTestUnlock) => () {
        final paper = test.paperFor(skill);
        if (paper == null) {
          return LevelCheckStartScreen(
            test: test,
            languageName: languageName,
            store: _store,
            retakeMode: _retakeMode,
            onBack: widget.services.nav.back,
            onStartSkill: _openSkill,
            onOpenResults: _openResults,
          );
        }
        return switch (paper.skill) {
          CheckSkill.reading || CheckSkill.listening => SkillRunnerScreen(
            key: ValueKey('skill-${paper.id}'),
            services: widget.services,
            test: test,
            paper: paper,
            store: _store,
            soundTestClipId: widget.soundTestClipId,
            onLeave: () => _openStart(retake: _retakeMode),
            onSkillFinished: (outcome) {
              setState(() {
                _sessionOutcomes[outcome.kept.skill] = outcome;
              });
            },
            onGoNextSkill: _openSkill,
            onOpenResults: _openResults,
          ),
          CheckSkill.writing => WritingRunnerScreen(
            key: ValueKey('skill-${paper.id}'),
            services: widget.services,
            test: test,
            paper: paper,
            store: _store,
            onLeave: () => _openStart(retake: _retakeMode),
            onSkillFinished: (outcome) {
              setState(() {
                _sessionOutcomes[outcome.kept.skill] = outcome;
              });
            },
            onGoNextSkill: _openSkill,
            onOpenResults: _openResults,
          ),
          CheckSkill.speaking => SpeakingRunnerScreen(
            key: ValueKey('skill-${paper.id}'),
            services: widget.services,
            test: test,
            paper: paper,
            store: _store,
            soundTestClipId: widget.soundTestClipId,
            soundTestUnlock: soundTestUnlock,
            onLeave: () => _openStart(retake: _retakeMode),
            onSkillFinished: (outcome) {
              setState(() {
                _sessionOutcomes[outcome.kept.skill] = outcome;
              });
            },
            onGoNextSkill: _openSkill,
            onOpenResults: _openResults,
          ),
        };
      }(),
      _ResultView() => LevelCheckResultScreen(
        store: _store,
        sessionOutcomes: Map<CheckSkill, SkillAttemptOutcome>.unmodifiable(
          _sessionOutcomes,
        ),
        onBack: () => _openStart(retake: false),
        onRetake: () => _openStart(retake: true),
        onStartLearning: () => widget.services.nav.go(const TabRoute('map')),
      ),
    };
  }
}

/// The screen of a test that is not ready for the course (level check or exam).
class CheckUnavailableScreen extends StatelessWidget {
  const CheckUnavailableScreen({
    super.key,
    required this.onBack,
    this.title = CheckWording.levelCheckTitle,
    this.message = CheckWording.testNotReady,
  });

  final VoidCallback onBack;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return NocheScreen(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 64,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(4, 0, 16, 0),
              child: Row(
                children: [
                  Pressable(
                    key: const Key('check-unavailable-back'),
                    onPressed: onBack,
                    semanticLabel: CheckWording.back,
                    disc: true,
                    builder: (context, _) => const SizedBox(
                      width: NocheSize.touch,
                      height: NocheSize.touch,
                      child: Center(
                        child: NocheIcon(
                          NocheIcons.back,
                          size: 24,
                          color: NocheColors.text,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NocheType.pageTitle.copyWith(
                          color: NocheColors.text,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsetsDirectional.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: NocheType.lessonPrompt.copyWith(
                        color: NocheColors.label,
                      ),
                    ),
                    const SizedBox(height: 24),
                    NochePrimaryButton(
                      label: CheckWording.back,
                      small: true,
                      onPressed: onBack,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
