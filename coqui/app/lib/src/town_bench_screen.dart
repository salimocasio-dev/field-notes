/// Hidden/dev-only Town phone speed test bench screen (`/dev/town-bench`, Gate #2).
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:app/src/motion.dart';
import 'package:app/src/town_bench_metrics.dart';
import 'package:app/src/town_bench_scene.dart';
import 'package:coqui_contracts/coqui_contracts.dart' show AppInfo;
import 'package:coqui_scenes/coqui_scenes.dart' show SetScene;
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart'
    show PixelFrameMetrics, PixelView, pixelViewScale;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart'
    show AssetBundle, Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

/// Stable widget keys for the Town phone speed test bench.
abstract final class TownBenchKeys {
  static const ValueKey<String> screen = ValueKey('town-bench-screen');
  static const ValueKey<String> startButton = ValueKey('town-bench-start');
  static const ValueKey<String> stopButton = ValueKey('town-bench-stop');
  static const ValueKey<String> travelOverlay = ValueKey(
    'town-bench-travel-overlay',
  );
  static const ValueKey<String> pixelStage = ValueKey('town-bench-pixel-stage');
  static const ValueKey<String> signOverlay = ValueKey(
    'town-bench-sign-overlay',
  );
  static const ValueKey<String> summaryCard = ValueKey(
    'town-bench-summary-card',
  );
  static const ValueKey<String> verdictBadge = ValueKey(
    'town-bench-verdict-badge',
  );
  static const ValueKey<String> copyJsonButton = ValueKey(
    'town-bench-copy-json',
  );
  static const ValueKey<String> copiedLabel = ValueKey(
    'town-bench-copied-label',
  );
  static const ValueKey<String> jsonPreview = ValueKey(
    'town-bench-json-preview',
  );
  static const ValueKey<String> runAgainButton = ValueKey(
    'town-bench-run-again',
  );
  static const ValueKey<String> closeButton = ValueKey('town-bench-close');
}

/// Lifecycle phase of [TownBenchScreen].
enum BenchPhase { idle, traveling, running, finalizing, completed }

/// Full-screen phone speed test bench running El colmado inside (`mostrador`)
/// at 14 fps with 4 walking actors, dynamic overlays, and Gate #2 metrics.
class TownBenchScreen extends StatefulWidget {
  const TownBenchScreen({
    super.key,
    this.bundle,
    this.appInfo,
    this.config = const TownBenchConfig(),
    this.onClose,
    this.debugNowMicros,
    this.debugNowEpochMicros,
    this.debugSceneLoader,
    this.debugFrameTimingFilter,
  });

  final AssetBundle? bundle;
  final AppInfo? appInfo;
  final TownBenchConfig config;
  final VoidCallback? onClose;

  @visibleForTesting
  final int Function()? debugNowMicros;

  @visibleForTesting
  final int Function()? debugNowEpochMicros;

  @visibleForTesting
  final Future<SetScene> Function()? debugSceneLoader;

  @visibleForTesting
  final bool Function(FrameTiming)? debugFrameTimingFilter;

  @override
  State<TownBenchScreen> createState() => _TownBenchScreenState();
}

class _TownBenchScreenState extends State<TownBenchScreen>
    with TickerProviderStateMixin {
  final Stopwatch _wallWatch = Stopwatch();
  late final AnimationController _travelController = AnimationController(
    vsync: this,
    value: 0.0,
    animationBehavior: AnimationBehavior.preserve,
  );

  BenchPhase _phase = BenchPhase.idle;
  TownBenchRunner? _runner;
  TownBenchRecorder _recorder = TownBenchRecorder();
  TownBenchReport? _report;
  Ticker? _ticker;
  bool _timingsAttached = false;
  bool _copied = false;
  String? _errorMessage;

  int _runId = 0;
  int _lastSimUs = -1;
  int _lastHudUpdateMs = 0;
  int _latestElapsedMs = 0;
  int? _lastPlayFrameUs;
  int? _playStartEpochUs;
  int? _playEndEpochUs;
  int _hudElapsedMs = 0;
  int _hudTicks = 0;
  int _hudToggles = 0;

  @override
  void initState() {
    super.initState();
    if (widget.config.autoStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _phase == BenchPhase.idle) {
          unawaited(_startBench());
        }
      });
    }
  }

  @override
  void dispose() {
    _runId++;
    _detachTimingsCallback();
    _ticker?.stop();
    _ticker?.dispose();
    _ticker = null;
    _travelController.dispose();
    _runner?.dispose();
    _runner = null;
    super.dispose();
  }

  int _nowMicros() =>
      widget.debugNowMicros?.call() ??
      (_wallWatch..start()).elapsedMicroseconds;

  int _nowEpochMicros() =>
      widget.debugNowEpochMicros?.call() ??
      DateTime.now().microsecondsSinceEpoch;

  void _attachTimingsCallback() {
    if (_timingsAttached) return;
    _timingsAttached = true;
    WidgetsBinding.instance.addTimingsCallback(_onFrameTimings);
  }

  void _detachTimingsCallback() {
    if (!_timingsAttached) return;
    _timingsAttached = false;
    WidgetsBinding.instance.removeTimingsCallback(_onFrameTimings);
  }

  void _onFrameTimings(List<FrameTiming> timings) {
    if (!mounted ||
        (_phase != BenchPhase.running && _phase != BenchPhase.finalizing)) {
      return;
    }
    final filter = widget.debugFrameTimingFilter;
    for (final t in timings) {
      if (filter != null && !filter(t)) continue;
      final finishWallUs = t.timestampInMicroseconds(
        FramePhase.rasterFinishWallTime,
      );
      if (finishWallUs > 0) {
        final startWallUs = finishWallUs - t.totalSpan.inMicroseconds;
        if (_playStartEpochUs != null && startWallUs < _playStartEpochUs!) {
          continue;
        }
        if (_playEndEpochUs != null && startWallUs > _playEndEpochUs!) {
          continue;
        }
      } else if (_phase != BenchPhase.running) {
        continue;
      }
      _recorder.recordFrameTiming(
        buildMs: t.buildDuration.inMicroseconds / 1000.0,
        rasterMs: t.rasterDuration.inMicroseconds / 1000.0,
        totalSpanMs: t.totalSpan.inMicroseconds / 1000.0,
      );
    }
  }

  void _onPixelMetrics(PixelFrameMetrics metrics) {
    if (!mounted) return;
    _recorder.recordUpload(metrics);
  }

  Future<void> _startBench() async {
    final runId = ++_runId;
    _detachTimingsCallback();
    _ticker?.stop();
    _ticker?.dispose();
    _ticker = null;
    _runner?.dispose();

    final runner = TownBenchRunner(
      bundle: widget.bundle,
      sceneLoader: widget.debugSceneLoader,
    );
    _runner = runner;
    _recorder = TownBenchRecorder()..markTravelStarted();
    _report = null;
    _copied = false;
    _errorMessage = null;
    _lastSimUs = -1;
    _lastHudUpdateMs = 0;
    _latestElapsedMs = 0;
    _lastPlayFrameUs = null;
    _playStartEpochUs = null;
    _playEndEpochUs = null;
    _hudElapsedMs = 0;
    _hudTicks = 0;
    _hudToggles = 0;

    setState(() {
      _phase = BenchPhase.traveling;
    });

    final travelDuration = widget.config.travelDurationMs == 750
        ? ShellMotion.townBenchTravel
        : Duration(milliseconds: widget.config.travelDurationMs); // non-motion
    _travelController
      ..duration = travelDuration
      ..value = 0.0;
    final travelStartUs = _nowMicros();
    final animFuture = _travelController
        .forward(from: 0.0)
        .orCancel
        .catchError((_) {});

    // Let the travel overlay render one frame before running the cold bake.
    await Future<void>.delayed(Duration.zero);
    if (!mounted || runId != _runId) return;

    try {
      await runner.init();
      if (!mounted || runId != _runId) return;
      runner.prebakeDuringTravel(_recorder, nowMicros: _nowMicros);
      runner.renderInitialFrame();
      final prepUs = _nowMicros() - travelStartUs;
      _recorder.recordTravelPrepElapsed(prepUs > 0 ? prepUs / 1000.0 : 0.0);
    } catch (error) {
      if (!mounted || runId != _runId) return;
      _travelController.stop();
      setState(() {
        _errorMessage = '$error';
        _phase = BenchPhase.idle;
      });
      return;
    }

    await animFuture;
    if (!mounted || runId != _runId) return;

    _enterPlayPhase(runId);
  }

  void _enterPlayPhase(int runId) {
    if (!mounted || runId != _runId) return;
    _recorder.markPlayStarted();
    _lastSimUs = -1;
    _lastHudUpdateMs = 0;
    _latestElapsedMs = 0;
    _lastPlayFrameUs = _nowMicros();
    _playStartEpochUs = _nowEpochMicros();
    _playEndEpochUs = null;
    _attachTimingsCallback();
    setState(() {
      _phase = BenchPhase.running;
    });
    _ticker = createTicker((elapsed) => _onTicker(elapsed, runId))..start();
  }

  void _onTicker(Duration elapsed, int runId) {
    if (!mounted || runId != _runId || _phase != BenchPhase.running) return;
    final nowUs = _nowMicros();
    final prevFrameUs = _lastPlayFrameUs;
    if (prevFrameUs != null) {
      final gapMs = (nowUs - prevFrameUs) / 1000.0;
      if (gapMs >= 0) {
        _recorder.recordPlayFrameGap(gapMs);
      }
    }
    _lastPlayFrameUs = nowUs;

    final runner = _runner;
    if (runner == null) return;

    final elapsedUs = elapsed.inMicroseconds;
    final elapsedMs = elapsed.inMilliseconds;
    _latestElapsedMs = elapsedMs;
    final tickStepUs = (1000000 / widget.config.targetFps).round();

    if (_lastSimUs < 0 || elapsedUs - _lastSimUs >= tickStepUs) {
      _lastSimUs = _lastSimUs < 0
          ? 0
          : _lastSimUs + ((elapsedUs - _lastSimUs) ~/ tickStepUs) * tickStepUs;
      runner.stepTick(
        elapsedPlayMs: elapsedMs,
        toggleIntervalMs: widget.config.toggleIntervalMs,
        recorder: _recorder,
        nowMicros: _nowMicros,
      );
      _hudTicks++;
      _hudToggles = _recorder.overlayToggles;
    }

    if (elapsedMs >= widget.config.durationMs) {
      unawaited(_finishBench(elapsedMs.toDouble(), stoppedEarly: false));
      return;
    }

    if (elapsedMs - _lastHudUpdateMs >= 500) {
      _lastHudUpdateMs = elapsedMs;
      setState(() {
        _hudElapsedMs = elapsedMs;
      });
    }
  }

  Future<void> _finishBench(
    double elapsedMs, {
    required bool stoppedEarly,
  }) async {
    if (!mounted || _phase != BenchPhase.running) return;
    final finishRunId = ++_runId;
    _ticker?.stop();
    _ticker?.dispose();
    _ticker = null;
    _playEndEpochUs = _nowEpochMicros();
    setState(() {
      _phase = BenchPhase.finalizing;
    });

    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || finishRunId != _runId) return;
    await Future<void>.delayed(const Duration(milliseconds: 50)); // non-motion
    if (!mounted || finishRunId != _runId) return;

    _detachTimingsCallback();
    final report = _recorder.buildReport(
      config: widget.config,
      platform: _buildPlatformInfo(),
      elapsedMs: elapsedMs,
      stoppedEarly: stoppedEarly,
    );
    setState(() {
      _report = report;
      _phase = BenchPhase.completed;
    });
  }

  TownBenchPlatformInfo _buildPlatformInfo() {
    final mq = MediaQuery.maybeOf(context);
    final view = View.of(context);
    final dpr = mq?.devicePixelRatio ?? view.devicePixelRatio;
    final size = mq?.size ?? (view.physicalSize / dpr);
    return TownBenchPlatformInfo(
      isWeb: kIsWeb,
      targetPlatform: defaultTargetPlatform.name,
      build: widget.appInfo?.build ?? 'dev',
      devicePixelRatio: dpr,
      viewportWidth: size.width,
      viewportHeight: size.height,
    );
  }

  Future<void> _copyReport() async {
    final report = _report;
    if (report == null) return;
    await Clipboard.setData(ClipboardData(text: report.toPrettyJson()));
    if (!mounted) return;
    setState(() {
      _copied = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      key: TownBenchKeys.screen,
      color: NocheColors.ground,
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsetsDirectional.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(),
              const SizedBox(height: 12),
              Expanded(child: _buildBody()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Town Speed Bench',
              style: NocheType.sheetTitle.copyWith(color: NocheColors.text),
            ),
            const SizedBox(height: 2),
            Text(
              'Gate #2 · El colmado inside · ${widget.config.targetFps} fps',
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            ),
          ],
        ),
      ),
      if (widget.onClose != null)
        NocheOutlineButton(
          key: TownBenchKeys.closeButton,
          label: 'Close',
          expand: false,
          onPressed: widget.onClose,
        ),
    ],
  );

  Widget _buildBody() => switch (_phase) {
    BenchPhase.idle => _buildIdle(),
    BenchPhase.traveling => _buildTraveling(),
    BenchPhase.running || BenchPhase.finalizing => _buildRunning(),
    BenchPhase.completed => _buildCompleted(),
  };

  Widget _buildIdle() {
    final durationS = (widget.config.durationMs / 1000).toStringAsFixed(0);
    final toggleS = (widget.config.toggleIntervalMs / 1000).toStringAsFixed(0);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: NocheCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Phone Speed Test Bench',
                style: NocheType.cardTitle.copyWith(color: NocheColors.text),
              ),
              const SizedBox(height: 8),
              Text(
                'Loads El colmado inside (mostrador), pre-bakes room states '
                'during travel, walks 4 pixel actors with shadows and depth '
                'sort at ${widget.config.targetFps} fps for ${durationS}s, and '
                'toggles dynamic door/light overlays every ${toggleS}s.',
                style: NocheType.body.copyWith(color: NocheColors.label),
              ),
              const SizedBox(height: 12),
              Text(
                'Pass limits: p95 tick <= 8.0 ms, max play pause <= 100.0 ms, '
                'first bake hidden in travel.',
                style: NocheType.bodySmall.copyWith(color: NocheColors.text),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorMessage!,
                  style: NocheType.bodySmall.copyWith(color: NocheColors.next),
                ),
              ],
              const SizedBox(height: 16),
              NochePrimaryButton(
                key: TownBenchKeys.startButton,
                label: 'Start speed bench',
                onPressed: () => unawaited(_startBench()),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTraveling() => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: NocheCard(
        key: TownBenchKeys.travelOverlay,
        variant: NocheCardVariant.highlight,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Traveling to El colmado…',
              style: NocheType.cardTitle.copyWith(color: NocheColors.text),
            ),
            const SizedBox(height: 12),
            AnimatedBuilder(
              animation: _travelController,
              builder: (context, _) => LinearProgressIndicator(
                value: _travelController.value,
                color: NocheColors.next,
                backgroundColor: NocheColors.line,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Pre-baking room states during transition (${widget.config.travelDurationMs} ms)',
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildRunning() {
    final runner = _runner;
    if (runner == null) return const SizedBox.shrink();
    final isFinalizing = _phase == BenchPhase.finalizing;
    final elapsedS = (_hudElapsedMs / 1000).toStringAsFixed(1);
    final totalS = (widget.config.durationMs / 1000).toStringAsFixed(0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                'Running · ${elapsedS}s / ${totalS}s · $_hudTicks ticks · $_hudToggles toggles',
                style: NocheType.bodySmall.copyWith(color: NocheColors.label),
              ),
            ),
            const SizedBox(width: 8),
            NocheOutlineButton(
              key: TownBenchKeys.stopButton,
              label: 'Stop',
              expand: false,
              onPressed: isFinalizing
                  ? null
                  : () => unawaited(
                      _finishBench(
                        _latestElapsedMs.toDouble(),
                        stoppedEarly: true,
                      ),
                    ),
            ),
          ],
        ),
        if (isFinalizing) ...[
          const SizedBox(height: 6),
          const Align(
            alignment: AlignmentDirectional.centerStart,
            child: NocheChip(label: 'Finalizing report...'),
          ),
        ],
        const SizedBox(height: 12),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final dpr =
                  MediaQuery.maybeDevicePixelRatioOf(context) ??
                  View.of(context).devicePixelRatio;
              final availW = constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : TownBenchRunner.frameW.toDouble();
              final constrainedW = constraints.maxHeight.isFinite
                  ? math.min(
                      availW,
                      constraints.maxHeight *
                          TownBenchRunner.frameW /
                          TownBenchRunner.frameH,
                    )
                  : availW;
              final scale = pixelViewScale(
                availableWidth: constrainedW,
                devicePixelRatio: dpr,
                width: TownBenchRunner.frameW,
              );
              final boxW = TownBenchRunner.frameW * scale / dpr;
              final boxH = TownBenchRunner.frameH * scale / dpr;
              return Center(
                child: SizedBox(
                  key: TownBenchKeys.pixelStage,
                  width: boxW,
                  height: boxH,
                  child: TownSignOverlay(
                    key: TownBenchKeys.signOverlay,
                    sceneWidth: TownBenchRunner.frameW,
                    sceneHeight: TownBenchRunner.frameH,
                    signs: [
                      for (final r in runner.signRects)
                        if (r.visible)
                          TownSignPlacement(
                            id: r.id,
                            text: 'OPEN · SHOP',
                            x: r.x,
                            y: r.y,
                            w: r.w,
                            h: r.h,
                          ),
                    ],
                    child: PixelView(
                      pixels: runner.display,
                      width: TownBenchRunner.frameW,
                      height: TownBenchRunner.frameH,
                      repaint: runner.repaint,
                      onFrameMetrics: _onPixelMetrics,
                      debugNowMicros: widget.debugNowMicros,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCompleted() {
    final report = _report;
    if (report == null) return const SizedBox.shrink();
    final passColor = report.passed ? NocheColors.right : NocheColors.next;
    final passLabel = report.passed
        ? 'PASS'
        : (!report.completedFullDuration ? 'INCOMPLETE' : 'FAIL');
    return SingleChildScrollView(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: NocheCard(
            key: TownBenchKeys.summaryCard,
            variant: report.passed
                ? NocheCardVariant.standard
                : NocheCardVariant.highlight,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Gate #2 Summary',
                        style: NocheType.cardTitle.copyWith(
                          color: NocheColors.text,
                        ),
                      ),
                    ),
                    Container(
                      key: TownBenchKeys.verdictBadge,
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: passColor,
                        borderRadius: BorderRadius.circular(
                          NocheSize.chipRadius,
                        ),
                      ),
                      child: Text(
                        passLabel,
                        style: NocheType.labelStrong.copyWith(
                          color: NocheColors.onAccent,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _metricRow(
                  'full duration',
                  report.completedFullDuration
                      ? 'YES (${(report.elapsedMs / 1000).toStringAsFixed(1)} s)'
                      : 'NO (stopped early at ${(report.elapsedMs / 1000).toStringAsFixed(1)} s)',
                  passed: report.completedFullDuration,
                ),
                _metricRow(
                  'p95 tick compute',
                  '${report.p95TickMs.toStringAsFixed(2)} ms <= ${townBenchP95TickLimitMs.toStringAsFixed(1)} ms',
                  passed: report.p95TickPassed,
                ),
                _metricRow(
                  'max play pause',
                  '${report.maxPlayPauseMs.toStringAsFixed(2)} ms <= ${townBenchMaxPlayPauseLimitMs.toStringAsFixed(1)} ms',
                  passed: report.maxPlayPausePassed,
                ),
                _metricRow(
                  'first bake in travel',
                  '${report.firstBakeHiddenInTravel ? 'YES' : 'NO'} (prep=${(report.travelPrepElapsedMs ?? report.totalFirstBakeMs).toStringAsFixed(1)} ms <= ${report.config.travelDurationMs} ms, play bakes: ${report.bakesDuringPlay})',
                  passed: report.firstBakeHiddenInTravel,
                ),
                const SizedBox(height: 12),
                Text(
                  'Series',
                  style: NocheType.rowTitle.copyWith(color: NocheColors.text),
                ),
                const SizedBox(height: 6),
                _seriesLine(
                  'Tick compute (ms)',
                  'n=${report.tickCompute.count}, p50=${report.tickCompute.p50.toStringAsFixed(2)}, '
                      'p95=${report.tickCompute.p95.toStringAsFixed(2)}, max=${report.tickCompute.max.toStringAsFixed(2)}',
                ),
                _seriesLine(
                  'Texture upload (ms)',
                  'n=${report.textureUpload.count}, p50=${report.textureUpload.p50.toStringAsFixed(2)}, '
                      'p95=${report.textureUpload.p95.toStringAsFixed(2)}, dropped=${report.droppedFrames}',
                ),
                _seriesLine(
                  'FrameTiming (ms)',
                  'n=${report.frameTotalSpan.count}, build p95=${report.frameBuild.p95.toStringAsFixed(2)}, '
                      'raster p95=${report.frameRaster.p95.toStringAsFixed(2)}, total max=${report.frameTotalSpan.max.toStringAsFixed(2)}',
                ),
                _seriesLine(
                  'Room bake (ms)',
                  'first=${report.firstBakeMs.toStringAsFixed(2)}, '
                      'cached=${report.cachedBakeMs.toStringAsFixed(2)}, '
                      'toggles=${report.overlayToggles}',
                ),
                const SizedBox(height: 16),
                NochePrimaryButton(
                  key: TownBenchKeys.copyJsonButton,
                  label: 'Copy JSON report',
                  onPressed: () => unawaited(_copyReport()),
                ),
                if (_copied) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Copied JSON report',
                    key: TownBenchKeys.copiedLabel,
                    textAlign: TextAlign.center,
                    style: NocheType.bodySmall.copyWith(
                      color: NocheColors.right,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                NocheOutlineButton(
                  key: TownBenchKeys.runAgainButton,
                  label: 'Run again',
                  onPressed: () => unawaited(_startBench()),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsetsDirectional.all(12),
                  decoration: BoxDecoration(
                    color: NocheColors.ground,
                    border: Border.all(color: NocheColors.line, width: 1),
                    borderRadius: BorderRadius.circular(NocheSize.tileRadius),
                  ),
                  child: SelectableText(
                    report.toPrettyJson(),
                    key: TownBenchKeys.jsonPreview,
                    style: NocheType.bodySmall.copyWith(
                      color: NocheColors.label,
                      textBaseline: TextBaseline.alphabetic,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _metricRow(String label, String value, {required bool passed}) =>
      Padding(
        padding: const EdgeInsetsDirectional.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: NocheType.bodySmall.copyWith(
                  color: passed ? NocheColors.right : NocheColors.next,
                ),
              ),
            ),
          ],
        ),
      );

  Widget _seriesLine(String label, String summary) => Padding(
    padding: const EdgeInsetsDirectional.only(bottom: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: NocheType.labelStrong.copyWith(color: NocheColors.text),
        ),
        Text(
          summary,
          style: NocheType.bodySmall.copyWith(color: NocheColors.label),
        ),
      ],
    ),
  );
}
