/// Which way the phone may turn: upright everywhere, sideways too on a video.
library;

import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Upright only: every route except a video.
const List<DeviceOrientation> uprightOnly = [DeviceOrientation.portraitUp];

/// A video may also turn sideways (portrait up stays first).
const List<DeviceOrientation> videoOrientations = [
  DeviceOrientation.portraitUp,
  DeviceOrientation.landscapeLeft,
  DeviceOrientation.landscapeRight,
];

/// The turns [route] allows.
List<DeviceOrientation> orientationsFor(AppRoute route) =>
    route is VideoRoute ? videoOrientations : uprightOnly;

/// Tells the platform which turns are allowed (`SystemChrome.setPreferredOrientations`).
typedef SetOrientations = Future<void> Function(
  List<DeviceOrientation> orientations,
);

/// Applies [orientationsFor] [route] while it is mounted, and puts the phone
/// upright again when it goes. With [enabled] false (the web build) it never
/// calls [setOrientations].
class RouteOrientation extends StatefulWidget {
  const RouteOrientation({
    required this.route,
    required this.child,
    this.setOrientations = SystemChrome.setPreferredOrientations,
    this.enabled = !kIsWeb,
    super.key,
  });

  final AppRoute route;
  final Widget child;
  final SetOrientations setOrientations;
  final bool enabled;

  @override
  State<RouteOrientation> createState() => _RouteOrientationState();
}

class _RouteOrientationState extends State<RouteOrientation> {
  List<DeviceOrientation>? _applied;

  void _apply(List<DeviceOrientation> next) {
    if (!widget.enabled) return;
    final last = _applied;
    if (last != null && listEquals(last, next)) return;
    _applied = next;
    unawaited(widget.setOrientations(next));
  }

  @override
  void initState() {
    super.initState();
    _apply(orientationsFor(widget.route));
  }

  @override
  void didUpdateWidget(RouteOrientation oldWidget) {
    super.didUpdateWidget(oldWidget);
    _apply(orientationsFor(widget.route));
  }

  @override
  void dispose() {
    if (widget.enabled && !listEquals(_applied, uprightOnly)) {
      unawaited(widget.setOrientations(uprightOnly));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
