/// The feature modules the web build loads only when first opened. The Town's startup JavaScript carries only what
/// the Town needs; a [DeferredModule] stands in for a feature module whose code lives in a deferred library. It
/// answers the same routes and tab as the module it wraps (its `owns` says which, written over every route), and shows
/// the part's loading surface until the library is there.
library;

import 'package:app/src/addresses.dart';
import 'package:app/src/loading.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// One deferred library: its `loadLibrary` tear-off, and whether it has arrived.
class DeferredPart {
  DeferredPart(this._loader);

  final Future<void> Function() _loader;
  bool _loaded = false;
  Future<void>? _pending;

  /// True once the library has loaded.
  bool get isLoaded => _loaded;

  /// Loads the library. The same future answers every call while it is pending; after a failure the next call
  /// tries again.
  Future<void> load() {
    if (_loaded) return Future<void>.value();
    return _pending ??= _run();
  }

  Future<void> _run() async {
    try {
      await _loader();
      _loaded = true;
    } catch (_) {
      _pending = null;
      rethrow;
    }
  }
}

/// A [FeatureModule] whose real module lives in a deferred library. The wrapper stays around the real screen even
/// after loading, so a screen opened before its library arrived keeps its state.
class DeferredModule implements FeatureModule {
  DeferredModule({
    required this.id,
    required this.part,
    required this.make,
    required this.owns,
    this.tabId,
  });

  @override
  final String id;

  /// The id of the tab the real module has, or null when it has none.
  final String? tabId;

  /// The deferred library this module lives in.
  final DeferredPart part;

  /// Builds the real module from the deferred library. Called only once it is loaded.
  final FeatureModule Function() make;

  /// Whether the real module answers [route]: the routes its `screenFor` does not answer with null.
  final bool Function(AppRoute route, Services s) owns;
  FeatureModule? _real;

  /// Loads the module's library.
  Future<void> load() => part.load();

  /// The real module. Only once the library is loaded.
  FeatureModule get real {
    if (!part.isLoaded) throw StateError('$id is not loaded yet');
    return _real ??= make();
  }

  @override
  FeatureTab? tab(Services s) {
    final declared = tabId;
    if (declared == null) return null;
    String? loadedId;
    if (part.isLoaded) {
      loadedId = real.tab(s)?.id;
      if (loadedId == null) return null;
    }
    return FeatureTab(
      id: loadedId ?? declared,
      label: '',
      icon: Icons.circle,
      builder: (context) => _DeferredScreen(
        part: part,
        nav: s.nav,
        build: (context) => real.tab(s)?.builder(context),
      ),
    );
  }

  @override
  Widget? screenFor(AppRoute route, Services s) {
    if (part.isLoaded) {
      final w = real.screenFor(route, s);
      return w == null
          ? null
          : _DeferredScreen(part: part, nav: s.nav, build: (_) => w);
    }
    if (!owns(route, s)) return null;
    return _DeferredScreen(
      part: part,
      nav: s.nav,
      build: (context) => real.screenFor(route, s),
    );
  }
}

class _DeferredScreen extends StatefulWidget {
  const _DeferredScreen({
    required this.part,
    required this.nav,
    required this.build,
  });

  final DeferredPart part;
  final AppNavigator nav;
  final Widget? Function(BuildContext context) build;

  @override
  State<_DeferredScreen> createState() => _DeferredScreenState();
}

class _DeferredScreenState extends State<_DeferredScreen> {
  bool _failed = false;
  bool _wentHome = false;

  @override
  void initState() {
    super.initState();
    if (!widget.part.isLoaded) _load();
  }

  void _load() {
    if (_failed) setState(() => _failed = false);
    widget.part.load().then<void>(
      (_) {
        if (mounted) setState(() {});
      },
      onError: (Object _) {
        if (mounted) setState(() => _failed = true);
      },
    );
  }

  void _home() => widget.nav.go(homeRoute);

  @override
  Widget build(BuildContext context) {
    if (widget.part.isLoaded) {
      final real = widget.build(context);
      if (real != null) return real;
      if (!_wentHome) {
        _wentHome = true;
        SchedulerBinding.instance.addPostFrameCallback((_) => _home());
      }
      return const SizedBox.shrink();
    }
    if (_failed) return LoadFailed(onRetry: _load, onHome: _home);
    return const ShellLoading.part();
  }
}
