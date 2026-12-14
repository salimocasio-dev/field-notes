import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_profile/src/wording.dart';
import 'package:material_ui/material_ui.dart';

Map<String, String> _knownLanguageNames(Services services) {
  final names = <String, String>{};
  for (final course in services.availableCourses) {
    final lang = course.language;
    names[lang.code] = lang.englishName;
  }
  final courseLang = services.course.language;
  names[courseLang.code] = courseLang.englishName;
  final progressLang = services.progress.language;
  names[progressLang.code] = progressLang.englishName;
  return names;
}

Future<({String? status, String? error})> _runBackupSave({
  required Services services,
}) async {
  final saver = services.backupFileSaver;
  if (saver == null) {
    return (status: null, error: backupErrorWriteFailed);
  }
  try {
    final text = await services.progressBackup!.makeFile();
    final made = DateTime.fromMillisecondsSinceEpoch(services.clock.nowMs());
    final place = await saver.save(backupFileName(made), text);
    if (place == null) {
      return (status: null, error: null);
    }
    return (status: backupSavedTo(place), error: null);
  } on Object {
    return (status: null, error: backupErrorWriteFailed);
  }
}

/// Opens the "Move my progress" sheet for saving or restoring a backup file.
Future<void> showMoveProgressSheet(
  BuildContext context,
  Services services,
) async {
  final dismissible = ValueNotifier<bool>(true);
  try {
    await showNocheSheet<void>(
      context,
      title: backupMoveTitle,
      dismissibleListenable: dismissible,
      builder: (context, close) => _MoveProgressSheet(
        services: services,
        onBusyChanged: (busy) => dismissible.value = !busy,
        onClose: close,
      ),
    );
  } finally {
    dismissible.dispose();
  }
}

class _MoveProgressSheet extends StatefulWidget {
  const _MoveProgressSheet({
    required this.services,
    required this.onBusyChanged,
    required this.onClose,
  });

  final Services services;
  final ValueChanged<bool> onBusyChanged;
  final VoidCallback onClose;

  @override
  State<_MoveProgressSheet> createState() => _MoveProgressSheetState();
}

class _MoveProgressSheetState extends State<_MoveProgressSheet> {
  bool _busy = false;
  String? _statusMessage;
  String? _errorMessage;
  String? _pendingText;
  BackupSummary? _pendingSummary;

  void _setBusy(bool busy) {
    if (_busy == busy) return;
    _busy = busy;
    widget.onBusyChanged(busy);
  }

  Future<void> _saveBackup() async {
    if (_busy) return;
    widget.services.haptics.tick();
    setState(() {
      _setBusy(true);
      _statusMessage = null;
      _errorMessage = null;
    });
    final result = await _runBackupSave(services: widget.services);
    if (!mounted) return;
    setState(() {
      _setBusy(false);
      _statusMessage = result.status;
      _errorMessage = result.error;
    });
  }

  Future<void> _openBackup() async {
    if (_busy) return;
    widget.services.haptics.tick();
    final picker = widget.services.filePicker;
    if (picker == null) {
      setState(() {
        _errorMessage = backupErrorPickerUnavailable;
        _statusMessage = null;
      });
      return;
    }

    setState(() {
      _setBusy(true);
      _statusMessage = null;
      _errorMessage = null;
    });

    try {
      final picked = await picker.pick(allowedExtensions: const ['json']);
      if (!mounted) return;
      if (picked == null) {
        setState(() {
          _setBusy(false);
        });
        return;
      }

      final String text;
      try {
        text = utf8.decode(picked.bytes);
      } on FormatException {
        setState(() {
          _setBusy(false);
          _errorMessage = backupErrorForReason(BackupFileReason.notBackup);
        });
        return;
      }

      final BackupSummary summary;
      try {
        summary = widget.services.progressBackup!.inspect(text);
      } on BackupFileException catch (e) {
        setState(() {
          _setBusy(false);
          _errorMessage = backupErrorForReason(e.reason);
        });
        return;
      } on Object {
        setState(() {
          _setBusy(false);
          _errorMessage = backupErrorForReason(BackupFileReason.damaged);
        });
        return;
      }

      setState(() {
        _setBusy(false);
        _pendingText = text;
        _pendingSummary = summary;
        _errorMessage = null;
        _statusMessage = null;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _setBusy(false);
        _errorMessage = backupErrorForReason(BackupFileReason.damaged);
      });
    }
  }

  void _cancelRestore() {
    if (_busy) return;
    widget.services.haptics.tick();
    setState(() {
      _pendingText = null;
      _pendingSummary = null;
      _errorMessage = null;
    });
  }

  Future<void> _confirmRestore() async {
    if (_busy) return;
    final text = _pendingText;
    if (text == null) return;
    widget.services.haptics.tick();
    setState(() {
      _setBusy(true);
      _errorMessage = null;
    });

    try {
      await widget.services.progressBackup!.restore(text);
      if (!mounted) return;
      _setBusy(false);
      widget.onClose();
    } on BackupFileException catch (e) {
      if (!mounted) return;
      setState(() {
        _setBusy(false);
        _pendingText = null;
        _pendingSummary = null;
        _errorMessage = backupErrorForReason(e.reason);
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _setBusy(false);
        _pendingText = null;
        _pendingSummary = null;
        _errorMessage = backupErrorForReason(BackupFileReason.writeFailed);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pendingSummary = _pendingSummary;
    final Widget content;
    if (pendingSummary != null) {
      content = Column(
        key: const Key('backup-restore-confirm-view'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NocheCard(
            child: Text(
              formatBackupSummary(
                pendingSummary,
                languageNames: _knownLanguageNames(widget.services),
              ),
              key: const Key('backup-restore-summary'),
              style: NocheType.body.copyWith(color: NocheColors.text),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            backupReplacePrompt,
            key: const Key('backup-restore-prompt'),
            style: NocheType.rowTitle.copyWith(color: NocheColors.text),
          ),
          const SizedBox(height: 16),
          NochePrimaryButton(
            key: const Key('backup-restore-confirm'),
            label: backupReplaceButton,
            onPressed: _busy ? null : _confirmRestore,
          ),
          const SizedBox(height: 12),
          NocheOutlineButton(
            key: const Key('backup-restore-cancel'),
            label: backupCancelButton,
            onPressed: _busy ? null : _cancelRestore,
          ),
        ],
      );
    } else {
      content = Column(
        key: const Key('move-progress-sheet'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            backupMoveIntro,
            style: NocheType.bodySmall.copyWith(color: NocheColors.label),
          ),
          const SizedBox(height: 16),
          NochePrimaryButton(
            key: const Key('backup-save-button'),
            label: backupSaveButton,
            onPressed: _busy ? null : _saveBackup,
          ),
          const SizedBox(height: 12),
          NocheOutlineButton(
            key: const Key('backup-open-button'),
            label: backupOpenButton,
            onPressed: _busy ? null : _openBackup,
          ),
          if (_statusMessage != null) ...[
            const SizedBox(height: 16),
            Text(
              _statusMessage!,
              key: const Key('backup-status-message'),
              style: NocheType.body.copyWith(color: NocheColors.text),
            ),
          ],
          if (_errorMessage != null) ...[
            const SizedBox(height: 16),
            Text(
              _errorMessage!,
              key: const Key('backup-error-message'),
              style: NocheType.body.copyWith(color: NocheColors.next),
            ),
          ],
        ],
      );
    }

    return SingleChildScrollView(
      key: const Key('move-progress-scroll'),
      primary: false,
      child: content,
    );
  }
}

/// Opens the two-step "Start over" sheet to erase all device progress.
Future<void> showStartOverSheet(BuildContext context, Services services) async {
  final dismissible = ValueNotifier<bool>(true);
  try {
    await showNocheSheet<void>(
      context,
      title: startOverTitle,
      dismissibleListenable: dismissible,
      builder: (context, close) => _StartOverSheet(
        services: services,
        onBusyChanged: (busy) => dismissible.value = !busy,
        onClose: close,
      ),
    );
  } finally {
    dismissible.dispose();
  }
}

class _StartOverSheet extends StatefulWidget {
  const _StartOverSheet({
    required this.services,
    required this.onBusyChanged,
    required this.onClose,
  });

  final Services services;
  final ValueChanged<bool> onBusyChanged;
  final VoidCallback onClose;

  @override
  State<_StartOverSheet> createState() => _StartOverSheetState();
}

class _StartOverSheetState extends State<_StartOverSheet> {
  bool _busy = false;
  bool _confirmingErase = false;
  String? _statusMessage;
  String? _errorMessage;

  void _setBusy(bool busy) {
    if (_busy == busy) return;
    _busy = busy;
    widget.onBusyChanged(busy);
  }

  Future<void> _saveBackupFirst() async {
    if (_busy) return;
    widget.services.haptics.tick();
    setState(() {
      _setBusy(true);
      _statusMessage = null;
      _errorMessage = null;
    });
    final result = await _runBackupSave(services: widget.services);
    if (!mounted) return;
    setState(() {
      _setBusy(false);
      _statusMessage = result.status;
      _errorMessage = result.error;
    });
  }

  void _proceedToSecondConfirm() {
    if (_busy) return;
    widget.services.haptics.tick();
    setState(() {
      _confirmingErase = true;
      _statusMessage = null;
      _errorMessage = null;
    });
  }

  Future<void> _confirmErase() async {
    if (_busy) return;
    widget.services.haptics.tick();
    setState(() {
      _setBusy(true);
      _errorMessage = null;
    });

    try {
      await widget.services.progressBackup!.eraseAll();
      if (!mounted) return;
      _setBusy(false);
      widget.onClose();
    } on Object {
      if (!mounted) return;
      setState(() {
        _setBusy(false);
        _errorMessage = startOverErrorEraseFailed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_confirmingErase) {
      return Column(
        key: const Key('start-over-step-2'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            startOverSecondConfirmTitle,
            style: NocheType.rowTitle.copyWith(color: NocheColors.text),
          ),
          const SizedBox(height: NocheSize.grid),
          Text(
            startOverSecondConfirmBody,
            style: NocheType.bodySmall.copyWith(color: NocheColors.label),
          ),
          if (_errorMessage != null) ...[
            const SizedBox(height: 16),
            Text(
              _errorMessage!,
              key: const Key('start-over-error-message'),
              style: NocheType.body.copyWith(color: NocheColors.next),
            ),
          ],
          const SizedBox(height: 16),
          NochePrimaryButton(
            key: const Key('start-over-erase-confirm'),
            label: startOverEraseEverythingButton,
            onPressed: _busy ? null : _confirmErase,
          ),
          const SizedBox(height: 12),
          NocheOutlineButton(
            key: const Key('start-over-erase-cancel'),
            label: backupCancelButton,
            onPressed: _busy ? null : widget.onClose,
          ),
        ],
      );
    }

    return Column(
      key: const Key('start-over-step-1'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          startOverIntro,
          style: NocheType.body.copyWith(color: NocheColors.text),
        ),
        const SizedBox(height: 12),
        for (final item in startOverEraseItems) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                startOverBullet,
                style: NocheType.bodySmall.copyWith(color: NocheColors.label),
              ),
              const SizedBox(width: NocheSize.grid),
              Expanded(
                child: Text(
                  item,
                  style: NocheType.bodySmall.copyWith(color: NocheColors.label),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
        ],
        if (_statusMessage != null) ...[
          const SizedBox(height: 12),
          Text(
            _statusMessage!,
            key: const Key('start-over-status-message'),
            style: NocheType.body.copyWith(color: NocheColors.text),
          ),
        ],
        if (_errorMessage != null) ...[
          const SizedBox(height: 12),
          Text(
            _errorMessage!,
            key: const Key('start-over-error-message'),
            style: NocheType.body.copyWith(color: NocheColors.next),
          ),
        ],
        const SizedBox(height: 16),
        NochePrimaryButton(
          key: const Key('start-over-save-backup'),
          label: startOverSaveBackupFirst,
          onPressed: _busy ? null : _saveBackupFirst,
        ),
        const SizedBox(height: 12),
        NocheOutlineButton(
          key: const Key('start-over-continue'),
          label: startOverContinueButton,
          onPressed: _busy ? null : _proceedToSecondConfirm,
        ),
        const SizedBox(height: 12),
        NocheOutlineButton(
          key: const Key('start-over-cancel'),
          label: backupCancelButton,
          onPressed: _busy ? null : widget.onClose,
        ),
      ],
    );
  }
}
