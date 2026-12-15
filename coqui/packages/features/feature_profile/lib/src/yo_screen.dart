import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_profile/src/about_sheet.dart';
import 'package:feature_profile/src/install_hint.dart';
import 'package:feature_profile/src/js.dart';
import 'package:feature_profile/src/language_chip.dart';
import 'package:feature_profile/src/me_data.dart';
import 'package:feature_profile/src/motion.dart';
import 'package:feature_profile/src/progress_backup_sheets.dart';
import 'package:feature_profile/src/study_bar_chart.dart';
import 'package:feature_profile/src/texts.dart';
import 'package:feature_profile/src/welcome.dart';
import 'package:feature_profile/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// The day the "speaking is not available" note was first shown on this page
/// (`app.html: NOTAPAG`). Lives as long as [Services] does.
final Expando<String> _notePage = Expando<String>('NOTAPAG');

/// The Noche Me tab (`docs/proyecto/noche/Noche-Yo.dc.html`, story N4.7 /
/// issue #107): header ("Me" + "How Coquí works"), stats card with 7-day
/// minutes bar chart, language card with place dashes and skill bars,
/// "Minutes a day" segmented control, and the scrolling settings rows
/// ("Speak in stories", "Level check", "About", and build number).
class YoScreen extends StatefulWidget {
  const YoScreen({
    super.key,
    required this.services,
    this.howItWorksStep,
    this.aboutOpen = false,
    this.minutesOn,
    this.stageMax,
    this.level,
  });

  final Services services;

  /// For a dev entry and its screenshots: open "How it works" at this step
  /// (0 to 1 for returning learners, 0 to 2 for first-time learners) as soon
  /// as the screen is up.
  final int? howItWorksStep;

  /// For a dev entry and its screenshots: open the About sheet as soon as the
  /// screen is up.
  final bool aboutOpen;

  /// Optional daily-minutes override; defaults to `readMinutesOn`
  /// (`LanguageProgress.minutesOn` with `raw['minutosDia']` fallback).
  final double Function(DateTime day)? minutesOn;

  /// Optional maximum mastery stage override; defaults to
  /// `LanguageProgress.stageMax`.
  final int? stageMax;

  /// Optional CEFR level override; defaults to `progress.cefrLevel`.
  final String? level;

  @override
  State<YoScreen> createState() => _YoScreenState();
}

class _YoScreenState extends State<YoScreen> {
  StreamSubscription<void>? _changes;
  StreamSubscription<TownSnapshot>? _townChanges;
  bool _active = false;

  // The once-a-day note can be hidden even when speech is unavailable.
  bool? _speechAvailable;

  /// notaHabla(): whether the speech-unavailable note is on this draw.
  bool _note = false;

  /// Guards concurrent `speech.available()` calls across rapid store saves.
  bool _asking = false;

  /// One-time iOS browser install hint.
  bool _hint = false;

  Services get _s => widget.services;
  ProgressStore get _progress => _s.progress;

  @override
  void initState() {
    super.initState();
    final step = widget.howItWorksStep;
    if (step != null || widget.aboutOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (step != null) {
          _openHow(step);
        } else {
          _openAbout();
        }
      });
    }
    _listen();
    _initHint();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The shell keeps visited tabs mounted. Speech may change while away.
    final active = TickerMode.valuesOf(context).enabled;
    if (_active == active) return;
    _active = active;
    if (_active) _checkSpeech();
  }

  void _listen() {
    _changes?.cancel();
    _changes = _progress.changes.listen((_) {
      if (!mounted) return;
      setState(() {});
      _checkSpeech();
    });
    _townChanges?.cancel();
    _townChanges = _s.townEngine?.changes.listen((_) {
      if (!mounted) return;
      setState(() {});
    });
  }

  @override
  void didUpdateWidget(YoScreen old) {
    super.didUpdateWidget(old);
    if (old.services != widget.services) {
      _speechAvailable = null;
      _note = false;
      _listen();
      _checkSpeech();
    }
  }

  @override
  void dispose() {
    _changes?.cancel();
    _townChanges?.cancel();
    super.dispose();
  }

  // ---- the install hint ----

  /// On an iPhone in the browser, not installed, and not shown before: show it,
  /// and remember in this feature's own storage space so it is shown once.
  void _initHint() {
    final i = _s.info;
    if (!(i.isWeb && i.isIos && !i.installed)) return;
    final store = _s.storage(installHintSpace);
    if (store.read(installHintKey) != null) return;
    _hint = true;
    store.write(installHintKey, '1');
  }

  // ---- notaHabla (app.html:466) ----

  Future<void> _checkSpeech() async {
    if (!_active || _asking) return;
    _asking = true;
    final services = _s;
    final bool available;
    try {
      available = await services.speech.available();
    } finally {
      _asking = false;
    }
    if (!mounted || !_active) return;
    if (services != _s) {
      _checkSpeech();
      return;
    }
    var show = false;
    if (!available) {
      final today = DateTime.fromMillisecondsSinceEpoch(
        _s.clock.nowMs(),
        isUtc: true,
      ).toIso8601String().substring(0, 10);
      if (_notePage[_s] != today) {
        if (_progress.setting('notaHabla') != today) {
          _progress.setSetting('notaHabla', today);
          _notePage[_s] = today;
          show = true;
        }
      } else {
        show = true;
      }
    }
    if (available != _speechAvailable || show != _note) {
      setState(() {
        _speechAvailable = available;
        _note = show;
      });
    }
  }

  void _setSpeakInStories(bool enabled) {
    _progress.setSetting('habla', enabled ? 1 : 0);
    _s.haptics.tick();
  }

  // ---- the sheets ----

  // app.html: bienvenida(0). Opens the Noche welcome sheet (N4.8b, #109).
  void _openHow([int step = 0]) {
    final seen = jsTruthy(_progress.setting('bienvenida'));
    final steps = ValueNotifier<int>(step);
    unawaited(
      showNocheSheet<void>(
        context,
        dismissible: seen,
        builder: (context, close) => welcomeRouteBody(
          services: _s,
          step: steps,
          onNew: () {
            _progress.setSetting('bienvenida', 1);
            close();
          },
          onLeave: close,
        ),
      ),
    );
  }

  void _openAbout() => unawaited(
    showNocheSheet<void>(
      context,
      title: aboutRow,
      builder: (context, close) => aboutSheetBody(),
    ),
  );

  void _openMoveProgress() {
    _s.haptics.tick();
    unawaited(showMoveProgressSheet(context, _s));
  }

  void _openStartOver() {
    _s.haptics.tick();
    unawaited(showStartOverSheet(context, _s));
  }

  // ---- the page ----

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    final canSpeak = _speechAvailable == true;
    final data = buildMeViewData(
      services: _s,
      minutesOn: widget.minutesOn,
      stageMax: widget.stageMax,
      level: widget.level,
    );
    final courseLocale = Locale(data.language.code);
    final pad = MediaQuery.paddingOf(context);

    return ColoredBox(
      color: NocheColors.ground,
      child: DefaultTextStyle.merge(
        style: NocheType.body.copyWith(color: NocheColors.text),
        child: IconTheme.merge(
          data: const IconThemeData(color: NocheColors.text),
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              top: pad.top,
              bottom: NocheSize.aboveTabBar + pad.bottom,
            ),
            child: ClipRect(
              child: SingleChildScrollView(
                key: const Key('me-scroll'),
                // Only the visible tab should answer the route's PageDown.
                primary: false,
                controller: _active
                    ? PrimaryScrollController.maybeOf(context)
                    : null,
                padding: const EdgeInsetsDirectional.only(bottom: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _MeHeader(onHowItWorks: _openHow),
                    if (_hint)
                      Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          16,
                          0,
                          16,
                          16,
                        ),
                        child: KeyedSubtree(
                          key: const Key('install-hint'),
                          child: NocheCard(
                            padding: installHintPadding,
                            child: InstallHint(
                              onDismiss: () => setState(() => _hint = false),
                            ),
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 16,
                      ),
                      child: _StatsCard(data: data),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        16,
                        16,
                        16,
                        0,
                      ),
                      child: _LanguageCard(
                        data: data,
                        courseLocale: courseLocale,
                        onOpenLanguages: () {
                          _s.haptics.tick();
                          _s.nav.go(const LanguagesRoute());
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        16,
                        16,
                        16,
                        0,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const NocheSectionLabel(
                            yoMinutesADay,
                            bottomGap: NocheSize.grid,
                          ),
                          NocheSegmented<int>(
                            key: const Key('yo-minutes-segmented'),
                            semanticLabel: yoMinutesADay,
                            role: NocheSegmentedRole.radioGroup,
                            selected: data.selectedMinutePill ?? -1,
                            options: [
                              for (final m in minutePills)
                                NocheSegmentOption<int>(
                                  value: m,
                                  label: minutePillLabel(m),
                                ),
                            ],
                            onChanged: (m) {
                              progress.setSetting('min', m);
                              _s.haptics.tick();
                            },
                          ),
                          const SizedBox(height: NocheSize.grid),
                          Text(
                            yoPlanSized,
                            key: const Key('yo-minutes-help'),
                            style: NocheType.bodySmall.copyWith(
                              color: NocheColors.label,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        16,
                        16,
                        16,
                        0,
                      ),
                      child: NocheCard(
                        padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            NocheSwitchRow(
                              key: const Key('yo-habla'),
                              label: yoSpeakInStories,
                              subtitle: _speechAvailable == false && !_note
                                  ? yoSpeechUnavailable
                                  : yoSpeakInStoriesHelp,
                              showTopBorder: false,
                              value: canSpeak && progress.setting('habla') != 0,
                              onChanged: canSpeak ? _setSpeakInStories : null,
                            ),
                            if (_note)
                              Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  top: 4,
                                  bottom: 12,
                                ),
                                child: Text(
                                  yoSpeechNote,
                                  key: const Key('yo-speech-note'),
                                  style: NocheType.bodySmall.copyWith(
                                    color: NocheColors.label,
                                  ),
                                ),
                              ),
                            _LevelCheckRow(
                              help: data.levelCheckHelp,
                              onStart: () {
                                _s.haptics.tick();
                                _s.nav.go(const LevelCheckRoute());
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_s.progressBackup != null) ...[
                      Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          16,
                          16,
                          16,
                          0,
                        ),
                        child: _MeActionRow(
                          key: const Key('yo-move-progress-row'),
                          label: backupMoveTitle,
                          onTap: _openMoveProgress,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          16,
                          16,
                          16,
                          0,
                        ),
                        child: _MeActionRow(
                          key: const Key('yo-start-over-row'),
                          label: startOverTitle,
                          onTap: _openStartOver,
                        ),
                      ),
                    ],
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        16,
                        16,
                        16,
                        0,
                      ),
                      child: _AboutRow(onTap: _openAbout),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        16,
                        16,
                        16,
                        0,
                      ),
                      child: Center(
                        child: NocheLtr(
                          child: Text(
                            meBuildLabel(_s.info.build),
                            key: const Key('build-number'),
                            style: NocheType.bodySmall.copyWith(
                              fontSize: 12,
                              height: 16 / 12,
                              color: NocheColors.label,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Top 64-high header: `"Me"` at start, outline pill `"How Coquí works"` at end
/// (`Noche-Yo.dc.html:19-22`).
class _MeHeader extends StatelessWidget {
  const _MeHeader({required this.onHowItWorks});

  final VoidCallback onHowItWorks;

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final textScaler = mediaQuery.textScaler;
    final textDirection = Directionality.of(context);

    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 16,
        vertical: NocheSize.grid,
      ),
      alignment: AlignmentDirectional.center,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // NochePill.outline lays out a single-line Text(softWrap: false)
          // inside 34 px of horizontal padding + border. Cap only the pill's
          // text scaling when needed so it neither overflows nor shrinks below
          // NocheSize.touch (48 dp).
          const pillChromeWidth = 34.0;
          final maxTextWidth = (constraints.maxWidth - pillChromeWidth).clamp(
            0.0,
            double.infinity,
          );
          final scaledPainter = TextPainter(
            text: TextSpan(text: meHowCoquiWorks, style: NocheType.button),
            textScaler: textScaler,
            maxLines: 1,
            textDirection: textDirection,
          )..layout();
          final scaledWidth = scaledPainter.width;
          scaledPainter.dispose();

          Widget pillWidget = NochePill.outline(
            key: const Key('yo-how-it-works'),
            label: meHowCoquiWorks,
            onPressed: onHowItWorks,
          );
          if (scaledWidth > maxTextWidth && maxTextWidth > 0) {
            final basePainter = TextPainter(
              text: TextSpan(text: meHowCoquiWorks, style: NocheType.button),
              textScaler: TextScaler.noScaling,
              maxLines: 1,
              textDirection: textDirection,
            )..layout();
            final baseWidth = basePainter.width;
            basePainter.dispose();
            if (baseWidth > 0) {
              final fitScale = (maxTextWidth / baseWidth) * 0.98;
              pillWidget = MediaQuery(
                data: mediaQuery.copyWith(
                  textScaler: TextScaler.linear(fitScale),
                ),
                child: pillWidget,
              );
            }
          }

          return SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: NocheSize.grid,
              runSpacing: NocheSize.grid,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    meTitle,
                    style: NocheType.pageTitle.copyWith(
                      color: NocheColors.text,
                    ),
                  ),
                ),
                pillWidget,
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Stats card (`Noche-Yo.dc.html:24-45`): total minutes studied across all
/// languages, streak flame + days (hidden at 0), and the 7-day minutes bar
/// chart with goal line.
class _StatsCard extends StatelessWidget {
  const _StatsCard({required this.data});

  final MeViewData data;

  @override
  Widget build(BuildContext context) {
    return NocheCard(
      key: const Key('me-stats-card'),
      padding: const EdgeInsetsDirectional.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.bottomStart,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      NocheLtr(
                        child: Text(
                          '${data.totalMinutes}',
                          key: const Key('me-total-minutes'),
                          style: NocheType.statNumber.copyWith(
                            color: NocheColors.text,
                          ),
                        ),
                      ),
                      const SizedBox(width: NocheSize.grid),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            meMinutesStudied,
                            maxLines: 1,
                            softWrap: false,
                            style: NocheType.button.copyWith(
                              height: 16 / 14,
                              color: NocheColors.text,
                            ),
                          ),
                          Text(
                            meAllLanguages,
                            maxLines: 1,
                            softWrap: false,
                            style: NocheType.body.copyWith(
                              height: 16 / 14,
                              color: NocheColors.label,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (data.streak > 0) ...[
                const SizedBox(width: NocheSize.grid),
                Row(
                  key: const Key('me-streak'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const NocheIcon(
                      NocheIcons.flame,
                      size: 18,
                      color: NocheColors.next,
                    ),
                    const SizedBox(width: NocheSize.grid),
                    NocheLtr(
                      child: Text(
                        data.streakLabel,
                        style: NocheType.rowTitle.copyWith(
                          height: 16 / 16,
                          color: NocheColors.text,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          MeStudyBarChart(
            key: const Key('me-week-chart'),
            goal: data.goalMinutes,
            barAreaHeight: 64,
            delay: NocheMotion.rowsAfter,
            semanticLabel: data.weekChartSemanticLabel,
            items: [
              for (final day in data.weekBars)
                NocheBarItem(
                  label: day.label,
                  value: day.minutes,
                  highlighted: day.isToday,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Language card (`Noche-Yo.dc.html:47-80`): language pill, level + place
/// progress, place dashes, Listening and Speaking progress bars, and Reading.
class _LanguageCard extends StatelessWidget {
  const _LanguageCard({
    required this.data,
    required this.courseLocale,
    required this.onOpenLanguages,
  });

  final MeViewData data;
  final Locale courseLocale;
  final VoidCallback onOpenLanguages;

  Widget _placeSummary(
    BuildContext context,
    Place place, {
    required CrossAxisAlignment crossAxisAlignment,
    required TextAlign textAlign,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: crossAxisAlignment,
      children: [
        NocheLtr(
          child: Text(
            mePlaceProgressLabel(
              level: data.level,
              placeNumber: place.n,
              placeTotal: data.placeTotal,
            ),
            key: const Key('me-place-progress'),
            textAlign: textAlign,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NocheType.rowTitle.copyWith(color: NocheColors.text),
          ),
        ),
        Text(
          place.name,
          key: const Key('me-place-name'),
          locale: courseLocale,
          textAlign: textAlign,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: NocheType.forScript(
            NocheType.body.copyWith(height: 16 / 14, color: NocheColors.label),
            data.language.script,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final place = data.currentPlace;
    final baseTitleSize = NocheType.rowTitle.fontSize ?? 16.0;
    final scaledTitleSize = MediaQuery.textScalerOf(context)
        .scale(baseTitleSize);
    final languageChip = LanguageChip(
      key: const Key('me-language-chip'),
      language: data.language,
      onPanel: true,
      onPressed: onOpenLanguages,
    );
    return NocheCard(
      key: const Key('me-language-card'),
      padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              if (place == null) {
                return Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: languageChip,
                );
              }
              final stackHeader =
                  scaledTitleSize > baseTitleSize * 1.2 ||
                  constraints.maxWidth < 280;
              if (stackHeader) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: languageChip,
                    ),
                    const SizedBox(height: NocheSize.grid),
                    _placeSummary(
                      context,
                      place,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      textAlign: TextAlign.start,
                    ),
                  ],
                );
              }
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  languageChip,
                  const SizedBox(width: 12),
                  Expanded(
                    child: _placeSummary(
                      context,
                      place,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      textAlign: Directionality.of(context) == TextDirection.rtl
                          ? TextAlign.start
                          : TextAlign.end,
                    ),
                  ),
                ],
              );
            },
          ),
          if (data.placeDashes.isNotEmpty) ...[
            const SizedBox(height: 16),
            NocheDashes(
              key: const Key('me-place-dashes'),
              states: data.placeDashes,
              gap: data.placeDashes.length > 10
                  ? NocheSize.grid / 2
                  : NocheSize.grid,
              semanticLabel: data.placeDashesSemanticLabel,
            ),
          ],
          const SizedBox(height: NocheSize.grid),
          _SkillProgressRow(
            key: const Key('me-skill-listening'),
            label: meListening,
            good: data.listeningGood,
            total: data.totalWords,
            fraction: data.listeningFraction,
          ),
          _SkillProgressRow(
            key: const Key('me-skill-speaking'),
            label: meSpeaking,
            good: data.speakingGood,
            total: data.totalWords,
            fraction: data.speakingFraction,
          ),
          _ReadingRow(
            key: const Key('me-skill-reading'),
            tracksReading: data.tracksReading,
          ),
        ],
      ),
    );
  }
}

class _SkillProgressRow extends StatelessWidget {
  const _SkillProgressRow({
    super.key,
    required this.label,
    required this.good,
    required this.total,
    required this.fraction,
  });

  final String label;
  final int good;
  final int total;
  final double fraction;

  @override
  Widget build(BuildContext context) {
    final labelStyle = NocheType.button.copyWith(color: NocheColors.text);
    final baseButtonFontSize = NocheType.button.fontSize ?? 14.0;
    final scaledButtonSize = MediaQuery.textScalerOf(context)
        .scale(baseButtonFontSize);

    final progressBar = NocheProgressBar(
      value: fraction,
      color: NocheColors.text,
      trackColor: NocheColors.line,
      height: 8,
      animateFrom: 0,
      delay: ProfileMotion.meSkillBarsDelay,
      semanticLabel: meSkillGoodSemanticLabel(good, total),
    );
    final countText = NocheLtr(
      child: Text(
        meSkillGoodLabel(good, total),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        softWrap: false,
        style: labelStyle,
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        const labelWidth = 80.0;
        const minCountWidth = 96.0;
        const minBarWidth = 64.0;
        const gaps = NocheSize.grid * 2;
        final useStacked =
            scaledButtonSize > baseButtonFontSize * 1.2 ||
            constraints.maxWidth <
                labelWidth + minBarWidth + minCountWidth + gaps;
        if (useStacked) {
          return Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              vertical: NocheSize.grid,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: NocheSize.grid,
                  runSpacing: NocheSize.grid / 2,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: labelStyle,
                    ),
                    countText,
                  ],
                ),
                const SizedBox(height: NocheSize.grid),
                progressBar,
              ],
            ),
          );
        }

        final maxCountWidth =
            constraints.maxWidth - labelWidth - minBarWidth - gaps;
        return ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Row(
            children: [
              SizedBox(
                width: labelWidth,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: labelStyle,
                ),
              ),
              const SizedBox(width: NocheSize.grid),
              Expanded(child: progressBar),
              const SizedBox(width: NocheSize.grid),
              ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: minCountWidth,
                  maxWidth: maxCountWidth,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  widthFactor: 1,
                  child: countText,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ReadingRow extends StatelessWidget {
  const _ReadingRow({super.key, required this.tracksReading});

  final bool tracksReading;

  @override
  Widget build(BuildContext context) {
    // Reading word mastery is not tracked in WordRecord yet, so show the honest
    // status line rather than inventing a 0-of-N progress count.
    final note = tracksReading ? meReadingOpenNote : meReadingNote;
    return SizedBox(
      height: 40,
      child: Row(
        children: [
          SizedBox(
            width: 80,
            child: Text(
              meReading,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NocheType.button.copyWith(color: NocheColors.text),
            ),
          ),
          const SizedBox(width: NocheSize.grid),
          Expanded(
            child: Text(
              note,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NocheType.body.copyWith(
                height: 14 / 14,
                color: NocheColors.label,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LevelCheckRow extends StatelessWidget {
  const _LevelCheckRow({required this.help, required this.onStart});

  final String help;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 12),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: NocheColors.line, width: 1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  yoLevelCheck,
                  style: NocheType.rowTitle.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    height: 20 / 15,
                    color: NocheColors.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  help,
                  style: NocheType.bodySmall.copyWith(
                    fontSize: 12,
                    height: 16 / 12,
                    color: NocheColors.label,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          NocheOutlineButton(
            key: const Key('yo-level-check'),
            label: yoStart,
            expand: false,
            onPressed: onStart,
          ),
        ],
      ),
    );
  }
}

class _MeActionRow extends StatelessWidget {
  const _MeActionRow({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return NocheCard(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 16,
        vertical: 16,
      ),
      onPressed: onTap,
      semanticLabel: label,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: NocheType.rowTitle.copyWith(color: NocheColors.text),
            ),
          ),
          const SizedBox(width: NocheSize.grid),
          ExcludeSemantics(
            child: Text(
              '›',
              style: NocheType.rowTitle.copyWith(color: NocheColors.label),
            ),
          ),
        ],
      ),
    );
  }
}

class _AboutRow extends StatelessWidget {
  const _AboutRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return NocheCard(
      key: const Key('about-row'),
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 16,
        vertical: 16,
      ),
      onPressed: onTap,
      semanticLabel: aboutRow,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            aboutRow,
            style: NocheType.rowTitle.copyWith(
              fontWeight: FontWeight.w600,
              fontSize: 15,
              height: 20 / 15,
              color: NocheColors.text,
            ),
          ),
          ExcludeSemantics(
            child: Text(
              '›',
              style: NocheType.rowTitle.copyWith(color: NocheColors.label),
            ),
          ),
        ],
      ),
    );
  }
}
