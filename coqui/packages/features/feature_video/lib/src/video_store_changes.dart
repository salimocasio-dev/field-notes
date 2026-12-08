/// Internal change-notification bus keyed by `feature_video`'s [KeyValueStore].
library;

import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';

final Expando<StreamController<void>> _storeControllers =
    Expando<StreamController<void>>('videoStoreChanges');

/// Broadcast stream firing after a mutation in `feature_video`'s [store].
Stream<void> videoStoreChanges(KeyValueStore store) =>
    (_storeControllers[store] ??= StreamController<void>.broadcast()).stream;

/// Notifies listeners of [videoStoreChanges] for [store], if any.
void notifyVideoStoreChanged(KeyValueStore store) {
  final controller = _storeControllers[store];
  if (controller != null && !controller.isClosed && controller.hasListener) {
    controller.add(null);
  }
}
