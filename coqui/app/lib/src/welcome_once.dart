/// The welcome is asked once per app. Its `bienvenida` setting is kept per language, so a language shown after one
/// whose welcome is finished takes the setting with it.
library;

import 'package:coqui_contracts/coqui_contracts.dart' show ProgressStore;

/// The setting the welcome writes when it is finished.
const String welcomeSettingKey = 'bienvenida';

/// One per app, told of every language's store as it is loaded.
class WelcomeOnce {
  ProgressStore? _active;

  /// [next] is the store of the language now loaded.
  void loaded(ProgressStore next) {
    final before = _active;
    _active = next;
    if (before == null || identical(before, next)) return;
    if (_finished(before) && !_finished(next)) {
      next.setSetting(welcomeSettingKey, 1);
    }
  }

  // as the welcome reads it: a JavaScript truth
  static bool _finished(ProgressStore store) {
    final value = store.setting(welcomeSettingKey);
    return value != null && value != 0 && value != false && value != '';
  }
}
