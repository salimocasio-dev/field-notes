/// The place gate: a story opens only once the code of its place's scenes is there.
///
/// On the web each place's scenes are a separate download (`coqui_scenes`: `loadPlaceScenes`); on a phone they are always
/// there, and the gate lets every route straight through.
library;

import 'dart:async';

import 'package:app/src/loading.dart';
import 'package:coqui_contracts/coqui_contracts.dart' show AppRoute, StoryRoute;
import 'package:coqui_scenes/coqui_scenes.dart'
    show loadPlaceScenes, placeScenesLoaded;
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:material_ui/material_ui.dart';

/// Wraps a module (the story's). A [StoryRoute] whose story is in a course place always gets the same wrapper, so the
/// shell's rebuilds keep the story's state. While the place's scenes are not loaded the wrapper shows the shell's loading
/// surface as they download, the failed surface with "Try again" if the download fails, and the module's own screen once
/// they are there; a place already loaded goes straight to the module's screen, with no load. Any other route, and a
/// story in no course place, gets the module's own screen as it is.
class PlaceCodeGate implements FeatureModule {
  PlaceCodeGate(
    this.inner, {
    this.load = loadPlaceScenes,
    this.loaded = placeScenesLoaded,
  });

  final FeatureModule inner;

  /// Makes a place's scenes' code available.
  final Future<void> Function(String placeId) load;

  /// Whether a place's scenes' code is available.
  final bool Function(String placeId) loaded;

  @override
  String get id => inner.id;

  @override
  FeatureTab? tab(Services s) => inner.tab(s);

  @override
  Widget? screenFor(AppRoute route, Services s) {
    final screen = inner.screenFor(route, s);
    if (screen == null || route is! StoryRoute) return screen;
    String? place;
    for (final p in s.course.places) {
      if (p.stories.contains(route.id)) {
        place = p.id;
        break;
      }
    }
    if (place == null) return screen;
    // Always the wrapper, even when the place is loaded: the shell asks again on every rebuild, and a different widget
    // type here would throw the story's state away.
    return _PlaceCodeLoading(
      key: ValueKey(route),
      place: place,
      load: load,
      loaded: loaded,
      child: screen,
    );
  }
}

class _PlaceCodeLoading extends StatefulWidget {
  const _PlaceCodeLoading({
    super.key,
    required this.place,
    required this.load,
    required this.loaded,
    required this.child,
  });

  final String place;
  final Future<void> Function(String placeId) load;
  final bool Function(String placeId) loaded;
  final Widget child;

  @override
  State<_PlaceCodeLoading> createState() => _PlaceCodeLoadingState();
}

enum _Phase { pending, failed, ready }

class _PlaceCodeLoadingState extends State<_PlaceCodeLoading> {
  late _Phase _phase = widget.loaded(widget.place)
      ? _Phase.ready
      : _Phase.pending;

  @override
  void initState() {
    super.initState();
    if (_phase == _Phase.pending) unawaited(_run());
  }

  Future<void> _run() async {
    try {
      await widget.load(widget.place);
      if (mounted) setState(() => _phase = _Phase.ready);
    } catch (_) {
      if (mounted) setState(() => _phase = _Phase.failed);
    }
  }

  void _retry() {
    setState(() => _phase = _Phase.pending);
    unawaited(_run());
  }

  @override
  Widget build(BuildContext context) => switch (_phase) {
    _Phase.pending => const ShellLoading(),
    _Phase.failed => LoadFailed(onRetry: _retry),
    _Phase.ready => widget.child,
  };
}
