import 'dart:async';

/// Runs one job at a time, in the order they were asked for. A job that throws gives its error to its
/// own caller and never stops the next job.
class SerialLock {
  Future<void> _tail = Future<void>.value();

  Future<T> run<T>(Future<T> Function() job) {
    final done = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        done.complete(await job());
      } catch (e, s) {
        done.completeError(e, s);
      }
    });
    return done.future;
  }
}
