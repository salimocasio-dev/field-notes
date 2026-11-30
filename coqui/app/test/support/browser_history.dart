import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// A browser's history for the app's tests: the steps the app reports (`routeInformationUpdated`, a new step or in
/// place of the one shown), and a [back] that answers, a moment later, with the address of the step behind
/// (`pushRouteInformation`, as the browser's `popstate` comes in on the web).
class FakeBrowserHistory {
  FakeBrowserHistory(this.tester, {List<String> behind = const []}) {
    for (final a in behind) {
      _steps.add((address: a, state: null));
    }
    _at = _steps.length - 1;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.navigation,
      _onCall,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.navigation,
        null,
      ),
    );
  }

  final WidgetTester tester;
  final List<({String address, Object? state})> _steps = [];
  int _at = -1;

  /// How many times [back] was called.
  int backs = 0;

  /// The addresses from the first step to the one shown now.
  List<String> get stack => [for (var i = 0; i <= _at; i++) _steps[i].address];

  /// The address shown now.
  String? get shown => _at < 0 ? null : _steps[_at].address;

  Future<Object?> _onCall(MethodCall call) async {
    if (call.method != 'routeInformationUpdated') return null;
    final args = (call.arguments as Map).cast<String, Object?>();
    final step = (address: args['uri']! as String, state: args['state']);
    if (args['replace'] == true && _at >= 0) {
      _steps[_at] = step;
    } else {
      _steps.removeRange(_at + 1, _steps.length);
      _steps.add(step);
      _at++;
    }
    return null;
  }

  /// Puts [addresses] behind the step shown now, in place of what was behind it: history the app did not make
  /// (an earlier visit, a step the app thought it replaced), or nothing at all.
  void rewriteBehind(List<String> addresses) {
    final shown = _steps[_at];
    _steps
      ..removeRange(0, _at + 1)
      ..insertAll(0, [
        for (final a in addresses) (address: a, state: null),
        shown,
      ]);
    _at = addresses.length;
  }

  /// `history.back()`: with a step behind, the browser shows it and tells the app its address, a moment later.
  void back() {
    backs++;
    if (_at <= 0) return; // nothing behind: the browser leaves the page, the app hears nothing
    _at--;
    final step = _steps[_at];
    Future<void>.delayed(Duration.zero, () async {
      final message = const JSONMethodCodec().encodeMethodCall(
        MethodCall('pushRouteInformation', {
          'location': step.address,
          'state': step.state,
        }),
      );
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.navigation.name,
        message,
        (_) {},
      );
    });
  }
}
