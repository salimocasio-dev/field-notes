import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart'
    show ImportFilePicker, PickedImportFile;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:web/web.dart' as web;

Future<Uint8List> _readFileBytes(web.File file) async =>
    (await file.arrayBuffer().toDart).toDart.asUint8List();

/// The [ImportFilePicker] of the web: an `<input type="file">`, opened inside
/// the learner's tap.
class WebImportFilePicker implements ImportFilePicker {
  WebImportFilePicker({
    @visibleForTesting Future<Uint8List> Function(web.File file)? readFile,
  }) : _readFile = readFile ?? _readFileBytes;

  final Future<Uint8List> Function(web.File file) _readFile;

  @override
  Future<PickedImportFile?> pick({required List<String> allowedExtensions}) {
    final accept = allowedExtensions
        .map((e) => e.trim().toLowerCase())
        .map((e) => e.startsWith('.') ? e.substring(1) : e)
        .where((e) => e.isNotEmpty)
        .map((e) => '.$e')
        .join(',');
    final input = web.document.createElement('input') as web.HTMLInputElement
      ..type = 'file'
      ..multiple = false;
    if (accept.isNotEmpty) input.accept = accept;
    input.style.display = 'none';

    final done = Completer<PickedImportFile?>();
    Future<void> finish(Future<PickedImportFile?> Function() work) async {
      if (done.isCompleted) return;
      try {
        final value = await work();
        if (!done.isCompleted) done.complete(value);
      } catch (e, s) {
        if (!done.isCompleted) done.completeError(e, s);
      } finally {
        input.remove();
      }
    }

    input.addEventListener(
      'cancel',
      ((web.Event _) => finish(() async => null)).toJS,
    );
    input.addEventListener(
      'change',
      ((web.Event _) => finish(() async {
        final files = input.files;
        if (files == null || files.length == 0) return null;
        final file = files.item(0);
        if (file == null) return null;
        try {
          return PickedImportFile(
            name: file.name,
            bytes: await _readFile(file),
          );
        } catch (e) {
          throw StateError('Could not read "${file.name}": $e');
        }
      })).toJS,
    );
    web.document.body!.append(input);
    // No await before this: browsers only open the picker inside the tap.
    input.click();
    return done.future;
  }
}
