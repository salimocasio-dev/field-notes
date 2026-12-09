import 'dart:async';
import 'dart:js_interop';

import 'package:coqui_contracts/coqui_contracts.dart' show BackupFileSaver;
import 'package:coqui_platform/src/backup/backup_file_saver.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:web/web.dart' as web;

/// The [BackupFileSaver] of the web: the text is made into a blob and the
/// browser downloads it under [save]'s file name. A browser cannot tell a
/// cancelled download, so [save] never completes with null.
class WebBackupFileSaver implements BackupFileSaver {
  WebBackupFileSaver({@visibleForTesting this.debugOnDownload});

  /// Called with the anchor instead of clicking it. For tests.
  final void Function(web.HTMLAnchorElement anchor)? debugOnDownload;

  @override
  Future<String?> save(String fileName, String text) async {
    checkBackupFileName(fileName);
    String? url;
    web.HTMLAnchorElement? anchor;
    try {
      final blob = web.Blob(
        [text.toJS].toJS,
        web.BlobPropertyBag(type: 'application/json'),
      );
      final made = web.URL.createObjectURL(blob);
      url = made;
      final a = web.document.createElement('a') as web.HTMLAnchorElement;
      anchor = a;
      a
        ..href = made
        ..download = fileName
        ..style.display = 'none';
      web.document.body!.append(a);
      final hook = debugOnDownload;
      if (hook != null) {
        hook(a);
      } else {
        a.click();
      }
    } catch (e) {
      if (url != null) web.URL.revokeObjectURL(url);
      if (e is Error || e is Exception) rethrow;
      throw StateError('Could not save "$fileName": $e');
    } finally {
      anchor?.remove();
    }
    // Safari needs the address for a while after the click.
    final done = url;
    Timer(const Duration(minutes: 1), () => web.URL.revokeObjectURL(done));
    return webBackupPlace;
  }
}
