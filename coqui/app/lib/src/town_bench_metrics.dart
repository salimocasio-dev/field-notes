/// Pure-Dart metrics, statistics, and Gate #2 pass/fail evaluator for the
/// Town phone speed test bench (`/dev/town-bench`).
library;

import 'dart:convert';

import 'package:coqui_wiring/coqui_wiring.dart' show PixelFrameMetrics;

/// Gate #2 maximum allowed p95 frame tick compute time in milliseconds.
const double townBenchP95TickLimitMs = 8.0;

/// Gate #2 maximum allowed pause during play in milliseconds.
const double townBenchMaxPlayPauseLimitMs = 100.0;

double _round3(double value) {
  if (!value.isFinite) return 0.0;
  return (value * 1000.0).roundToDouble() / 1000.0;
}

/// Configuration for a Town phone speed test bench run.
final class TownBenchConfig {
  const TownBenchConfig({
    this.durationMs = 180000,
    this.toggleIntervalMs = 10000,
    this.travelDurationMs = 750,
    this.targetFps = 14,
    this.autoStart = false,
  });

  /// Parses optional query overrides (`duration` in s, `toggle` in s,
  /// `travel` in ms, `autostart=1`).
  factory TownBenchConfig.fromQuery(Map<String, String> q) => TownBenchConfig(
    durationMs: _posInt(q['duration'], 180, 1, 600) * 1000,
    toggleIntervalMs: _posInt(q['toggle'], 10, 1, 120) * 1000,
    travelDurationMs: _posInt(q['travel'], 750, 50, 5000),
    autoStart: q['autostart'] == '1',
  );

  final int durationMs;
  final int toggleIntervalMs;
  final int travelDurationMs;
  final int targetFps;
  final bool autoStart;

  static int _posInt(String? raw, int fallback, int min, int max) {
    final parsed = int.tryParse(raw ?? '');
    if (parsed == null || parsed <= 0) return fallback;
    return parsed.clamp(min, max);
  }
}

/// Summary percentiles for a numeric metric series.
final class BenchSeriesStats {
  const BenchSeriesStats({
    required this.count,
    required this.min,
    required this.p50,
    required this.p95,
    required this.max,
    required this.mean,
  });

  /// Computes nearest-rank p50/p95 and min/max/mean from [samples].
  factory BenchSeriesStats.fromSamples(List<double> samples) {
    if (samples.isEmpty) {
      return const BenchSeriesStats(
        count: 0,
        min: 0.0,
        p50: 0.0,
        p95: 0.0,
        max: 0.0,
        mean: 0.0,
      );
    }
    final sorted = List<double>.of(samples)..sort();
    final n = sorted.length;
    final p50 = sorted[((n * 0.50).ceil() - 1).clamp(0, n - 1)];
    final p95 = sorted[((n * 0.95).ceil() - 1).clamp(0, n - 1)];
    var sum = 0.0;
    for (final v in sorted) {
      sum += v;
    }
    return BenchSeriesStats(
      count: n,
      min: sorted.first,
      p50: p50,
      p95: p95,
      max: sorted.last,
      mean: sum / n,
    );
  }

  final int count;
  final double min;
  final double p50;
  final double p95;
  final double max;
  final double mean;

  Map<String, Object?> toJson() => {
    'count': count,
    'min': _round3(min),
    'p50': _round3(p50),
    'p95': _round3(p95),
    'max': _round3(max),
    'mean': _round3(mean),
  };
}

/// Device and viewport metadata captured for a Town bench run.
final class TownBenchPlatformInfo {
  const TownBenchPlatformInfo({
    required this.isWeb,
    required this.targetPlatform,
    required this.build,
    required this.devicePixelRatio,
    required this.viewportWidth,
    required this.viewportHeight,
  });

  final bool isWeb;
  final String targetPlatform;
  final String build;
  final double devicePixelRatio;
  final double viewportWidth;
  final double viewportHeight;

  Map<String, Object?> toJson() => {
    'is_web': isWeb,
    'target_platform': targetPlatform,
    'build': build,
    'device_pixel_ratio': _round3(devicePixelRatio),
    'viewport_width': _round3(viewportWidth),
    'viewport_height': _round3(viewportHeight),
  };
}

/// Complete Gate #2 benchmark report with all 4 metric series and pass/fail checks.
final class TownBenchReport {
  const TownBenchReport({
    required this.config,
    required this.platform,
    required this.elapsedMs,
    required this.stoppedEarly,
    required this.completedFullDuration,
    required this.overlayToggles,
    required this.tickCompute,
    required this.textureUpload,
    required this.droppedFrames,
    required this.frameBuild,
    required this.frameRaster,
    required this.frameTotalSpan,
    required this.firstBakeByStateMs,
    required this.cachedBakeByStateMs,
    required this.firstBakeMs,
    required this.totalFirstBakeMs,
    required this.cachedBakeMs,
    this.travelPrepElapsedMs,
    required this.bakesDuringPlay,
    required this.firstBakeHiddenInTravel,
    required this.p95TickMs,
    required this.maxPlayPauseMs,
    required this.p95TickPassed,
    required this.maxPlayPausePassed,
    required this.passed,
  });

  final TownBenchConfig config;
  final TownBenchPlatformInfo platform;
  final double elapsedMs;
  final bool stoppedEarly;
  final bool completedFullDuration;
  final int overlayToggles;
  final BenchSeriesStats tickCompute;
  final BenchSeriesStats textureUpload;
  final int droppedFrames;
  final BenchSeriesStats frameBuild;
  final BenchSeriesStats frameRaster;
  final BenchSeriesStats frameTotalSpan;
  final Map<String, double> firstBakeByStateMs;
  final Map<String, double> cachedBakeByStateMs;
  final double firstBakeMs;
  final double totalFirstBakeMs;
  final double cachedBakeMs;
  final double? travelPrepElapsedMs;
  final int bakesDuringPlay;
  final bool firstBakeHiddenInTravel;
  final double p95TickMs;
  final double maxPlayPauseMs;
  final bool p95TickPassed;
  final bool maxPlayPausePassed;
  final bool passed;

  Map<String, Object?> toJson() => {
    'schema_version': 1,
    'bench': 'town_phone_speed_gate_2',
    'room': 'colmado_dentro',
    'target_fps': config.targetFps,
    'duration_s': _round3(config.durationMs / 1000.0),
    'elapsed_s': _round3(elapsedMs / 1000.0),
    'toggle_interval_s': _round3(config.toggleIntervalMs / 1000.0),
    'overlay_toggles': overlayToggles,
    'travel_duration_ms': config.travelDurationMs,
    'platform': platform.toJson(),
    'criteria': {
      'completed_full_duration': completedFullDuration,
      'stopped_early': stoppedEarly,
      'p95_tick_ms': _round3(p95TickMs),
      'p95_tick_limit_ms': townBenchP95TickLimitMs,
      'p95_tick_passed': p95TickPassed,
      'max_play_pause_ms': _round3(maxPlayPauseMs),
      'max_play_pause_limit_ms': townBenchMaxPlayPauseLimitMs,
      'max_play_pause_passed': maxPlayPausePassed,
      'first_bake_hidden_in_travel': firstBakeHiddenInTravel,
      'passed': passed,
    },
    'series': {
      'tick_compute_ms': tickCompute.toJson(),
      'texture_upload_ms': {
        ...textureUpload.toJson(),
        'dropped_frames': droppedFrames,
      },
      'frame_timings_ms': {
        'count': frameTotalSpan.count,
        'build': frameBuild.toJson(),
        'raster': frameRaster.toJson(),
        'total_span': frameTotalSpan.toJson(),
      },
      'room_bake_ms': {
        'first_bake_ms': _round3(firstBakeMs),
        'total_first_bake_ms': _round3(totalFirstBakeMs),
        'cached_bake_ms': _round3(cachedBakeMs),
        'travel_prep_elapsed_ms': travelPrepElapsedMs == null
            ? null
            : _round3(travelPrepElapsedMs!),
        'first_by_state_ms': {
          for (final e in firstBakeByStateMs.entries) e.key: _round3(e.value),
        },
        'cached_by_state_ms': {
          for (final e in cachedBakeByStateMs.entries) e.key: _round3(e.value),
        },
        'bakes_during_play': bakesDuringPlay,
      },
    },
  };

  /// Pretty-printed JSON string suitable for clipboard copy and inspection.
  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());
}

/// Collects timing samples across travel pre-bake and play ticks, then builds
/// a [TownBenchReport].
class TownBenchRecorder {
  bool _inTravel = false;
  bool _inPlay = false;
  bool _hadUnplannedBake = false;

  final List<double> _tickComputeSamples = <double>[];
  final List<double> _textureUploadSamples = <double>[];
  int _droppedFrames = 0;

  final List<double> _frameBuildSamples = <double>[];
  final List<double> _frameRasterSamples = <double>[];
  final List<double> _frameTotalSpanSamples = <double>[];

  final Map<String, double> _firstBakeByStateMs = <String, double>{};
  final Map<String, double> _cachedBakeByStateMs = <String, double>{};
  int _bakesDuringPlay = 0;
  int _overlayToggles = 0;
  double _maxPlayPauseMs = 0.0;
  double? _travelPrepElapsedMs;

  /// Number of dynamic overlay toggles recorded so far.
  int get overlayToggles => _overlayToggles;

  /// Records total wall-clock elapsed time for travel preparation in ms.
  void recordTravelPrepElapsed(double ms) {
    _travelPrepElapsedMs = ms;
  }

  /// Marks the start of the map travel transition (when first bakes are allowed).
  void markTravelStarted() {
    _inTravel = true;
    _inPlay = false;
  }

  /// Marks the start of interactive play (when any cold room bake is a failure).
  void markPlayStarted() {
    _inTravel = false;
    _inPlay = true;
  }

  void _foldPause(double ms) {
    if (ms > _maxPlayPauseMs) {
      _maxPlayPauseMs = ms;
    }
  }

  /// Records either a cold first room bake or a cached [BakedSet] restore.
  void recordRoomBake({
    required String stateKey,
    required double durationMs,
    required bool isCached,
  }) {
    if (!isCached) {
      if (_inTravel && !_inPlay) {
        _firstBakeByStateMs[stateKey] = durationMs;
      } else if (_inPlay) {
        _bakesDuringPlay++;
        _hadUnplannedBake = true;
        _foldPause(durationMs);
      } else {
        _hadUnplannedBake = true;
      }
      return;
    }
    _cachedBakeByStateMs[stateKey] = durationMs;
  }

  /// Records a single 14 fps simulation + pixel render tick duration in ms.
  void recordTickCompute(double ms) {
    _tickComputeSamples.add(ms);
    _foldPause(ms);
  }

  /// Records a completed GPU pixel texture upload from `PixelView`.
  void recordUpload(PixelFrameMetrics metrics) {
    _textureUploadSamples.add(metrics.uploadMs);
    _droppedFrames += metrics.droppedFrames;
    if (_inPlay) {
      _foldPause(metrics.uploadMs);
    }
  }

  /// Records Flutter engine `FrameTiming` metrics during play.
  void recordFrameTiming({
    required double buildMs,
    required double rasterMs,
    required double totalSpanMs,
  }) {
    _frameBuildSamples.add(buildMs);
    _frameRasterSamples.add(rasterMs);
    _frameTotalSpanSamples.add(totalSpanMs);
    _foldPause(totalSpanMs);
  }

  /// Records wall-clock gap between consecutive frames during play.
  void recordPlayFrameGap(double gapMs) {
    _foldPause(gapMs);
  }

  /// Records a dynamic overlay toggle (door/light) without re-baking.
  void recordOverlayToggle() {
    _overlayToggles++;
  }

  /// Summarizes all recorded samples and evaluates the Gate #2 pass criteria.
  TownBenchReport buildReport({
    required TownBenchConfig config,
    required TownBenchPlatformInfo platform,
    required double elapsedMs,
    bool stoppedEarly = false,
  }) {
    final tickCompute = BenchSeriesStats.fromSamples(_tickComputeSamples);
    final textureUpload = BenchSeriesStats.fromSamples(_textureUploadSamples);
    final frameBuild = BenchSeriesStats.fromSamples(_frameBuildSamples);
    final frameRaster = BenchSeriesStats.fromSamples(_frameRasterSamples);
    final frameTotalSpan = BenchSeriesStats.fromSamples(_frameTotalSpanSamples);

    final firstBakeMs = _firstBakeByStateMs.isEmpty
        ? 0.0
        : _firstBakeByStateMs.values.reduce((a, b) => a > b ? a : b);
    var totalFirstBakeMs = 0.0;
    for (final v in _firstBakeByStateMs.values) {
      totalFirstBakeMs += v;
    }
    final cachedBakeMs = _cachedBakeByStateMs.isEmpty
        ? 0.0
        : _cachedBakeByStateMs.values.reduce((a, b) => a > b ? a : b);

    final completedFullDuration =
        !stoppedEarly && elapsedMs >= config.durationMs;
    final p95TickMs = tickCompute.p95;
    final maxPlayPauseMs = _maxPlayPauseMs;
    final p95TickPassed =
        tickCompute.count > 0 && p95TickMs <= townBenchP95TickLimitMs;
    final maxPlayPausePassed =
        tickCompute.count > 0 && maxPlayPauseMs <= townBenchMaxPlayPauseLimitMs;
    final effectiveTravelPrepMs = _travelPrepElapsedMs ?? totalFirstBakeMs;
    final firstBakeHiddenInTravel =
        _firstBakeByStateMs.isNotEmpty &&
        !_hadUnplannedBake &&
        _bakesDuringPlay == 0 &&
        totalFirstBakeMs <= config.travelDurationMs &&
        effectiveTravelPrepMs <= config.travelDurationMs;
    final passed =
        completedFullDuration &&
        p95TickPassed &&
        maxPlayPausePassed &&
        firstBakeHiddenInTravel;

    return TownBenchReport(
      config: config,
      platform: platform,
      elapsedMs: elapsedMs,
      stoppedEarly: stoppedEarly,
      completedFullDuration: completedFullDuration,
      overlayToggles: _overlayToggles,
      tickCompute: tickCompute,
      textureUpload: textureUpload,
      droppedFrames: _droppedFrames,
      frameBuild: frameBuild,
      frameRaster: frameRaster,
      frameTotalSpan: frameTotalSpan,
      firstBakeByStateMs: Map<String, double>.unmodifiable(_firstBakeByStateMs),
      cachedBakeByStateMs: Map<String, double>.unmodifiable(
        _cachedBakeByStateMs,
      ),
      firstBakeMs: firstBakeMs,
      totalFirstBakeMs: totalFirstBakeMs,
      cachedBakeMs: cachedBakeMs,
      travelPrepElapsedMs: _travelPrepElapsedMs,
      bakesDuringPlay: _bakesDuringPlay,
      firstBakeHiddenInTravel: firstBakeHiddenInTravel,
      p95TickMs: p95TickMs,
      maxPlayPauseMs: maxPlayPauseMs,
      p95TickPassed: p95TickPassed,
      maxPlayPausePassed: maxPlayPausePassed,
      passed: passed,
    );
  }
}
