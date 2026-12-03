import 'package:coqui_contracts/coqui_contracts.dart'
    show ImportFilePicker, PickedImportFile;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

/// The import types the picker knows, by extension: the MIME type Android
/// filters by and the uniform type identifier iOS filters by.
const Map<String, ({String mime, String uti})> _knownTypes = {
  'epub': (mime: 'application/epub+zip', uti: 'org.idpf.epub-container'),
  'pdf': (mime: 'application/pdf', uti: 'com.adobe.pdf'),
  'txt': (mime: 'text/plain', uti: 'public.plain-text'),
  'docx': (
    mime: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    uti: 'org.openxmlformats.wordprocessingml.document',
  ),
};

Future<XFile?> _systemOpenFile(List<XTypeGroup> groups) =>
    openFile(acceptedTypeGroups: groups);

/// The [ImportFilePicker] of a phone build: the system document picker
/// through file_selector.
class IoImportFilePicker implements ImportFilePicker {
  IoImportFilePicker({
    @visibleForTesting
    Future<XFile?> Function(List<XTypeGroup> groups)? openFile,
  }) : _open = openFile ?? _systemOpenFile;

  final Future<XFile?> Function(List<XTypeGroup> groups) _open;

  /// Opens the picker for [allowedExtensions].
  ///
  /// A filter needs all three lists in its one group: iOS throws an
  /// ArgumentError for a group with no uniform type identifier, and Android
  /// filters by MIME type only. The contract lets the filter be a suggestion
  /// (callers check the extension of the file that comes back), so an
  /// extension this picker cannot describe in all three ways, or no extension
  /// at all, means no filter.
  @override
  Future<PickedImportFile?> pick({
    required List<String> allowedExtensions,
  }) async {
    final extensions = allowedExtensions
        .map((e) => e.trim().toLowerCase())
        .map((e) => e.startsWith('.') ? e.substring(1) : e)
        .where((e) => e.isNotEmpty)
        .toList();
    final filtered =
        extensions.isNotEmpty && extensions.every(_knownTypes.containsKey);
    final groups = filtered
        ? [
            XTypeGroup(
              extensions: extensions,
              mimeTypes: [for (final e in extensions) _knownTypes[e]!.mime],
              uniformTypeIdentifiers: [
                for (final e in extensions) _knownTypes[e]!.uti,
              ],
            ),
          ]
        : <XTypeGroup>[];
    // An error from the picker itself (Android reports an unreadable file
    // that way) goes to the caller as it is.
    final file = await _open(groups);
    if (file == null) return null;
    try {
      return PickedImportFile(name: file.name, bytes: await file.readAsBytes());
    } catch (e, s) {
      Error.throwWithStackTrace(
        StateError('Could not read "${file.name}": $e'),
        s,
      );
    }
  }
}

/// The picker for this host, or null where there is none: [IoImportFilePicker]
/// on Android and iOS, the only phone builds the contract names.
ImportFilePicker? importFilePickerFor({
  required bool isAndroid,
  required bool isIos,
}) => isAndroid || isIos ? IoImportFilePicker() : null;
