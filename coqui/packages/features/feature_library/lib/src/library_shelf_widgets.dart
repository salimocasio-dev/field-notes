import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_library/src/wording.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';

/// Bookcase shelf plank (`Noche-Biblioteca-Cerrado.dc.html`): 4 of `line` with
/// top-start/top-end radius 2 on 8 of `chip` with bottom-start/bottom-end
/// radius 4, inset symmetrically by 16 on start and end.
class LibraryShelfPlank extends StatelessWidget {
  const LibraryShelfPlank({super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Padding(
      padding: const EdgeInsetsDirectional.only(end: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 4,
            decoration: const BoxDecoration(
              color: NocheColors.line,
              borderRadius: BorderRadiusDirectional.only(
                topStart: Radius.circular(2),
                topEnd: Radius.circular(2),
              ),
            ),
          ),
          Container(
            height: 8,
            decoration: const BoxDecoration(
              color: NocheColors.chip,
              borderRadius: BorderRadiusDirectional.only(
                bottomStart: Radius.circular(4),
                bottomEnd: Radius.circular(4),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class LibraryReadBadge extends StatelessWidget {
  const LibraryReadBadge({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context) => Container(
    key: Key('library-read-badge:$id'),
    padding: const EdgeInsetsDirectional.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: NocheColors.ground,
      border: Border.all(color: NocheColors.line, width: 1),
      borderRadius: BorderRadius.circular(NocheSize.pillRadius),
    ),
    child: NocheLtr(
      child: Text(
        LibraryWording.readBadge,
        maxLines: 1,
        softWrap: false,
        style: NocheType.labelStrong.copyWith(color: NocheColors.text),
      ),
    ),
  );
}

/// Holding a shelf item opens the remove sheet; a screen reader gets the same
/// as a "Remove from library" action on the item.
class RemovableShelfItem extends StatelessWidget {
  const RemovableShelfItem({
    super.key,
    required this.onLongPress,
    required this.child,
  });

  final VoidCallback? onLongPress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final action = onLongPress;
    if (action == null) return child;
    return Semantics(
      customSemanticsActions: {
        const CustomSemanticsAction(label: LibraryWording.removeFromLibrary):
            action,
      },
      child: GestureDetector(onLongPress: action, child: child),
    );
  }
}

/// The remove sheet's body: what goes, then Cancel and Remove. Remove waits
/// for the store; a failure keeps the sheet open with one line saying so.
class LibraryRemoveSheetBody extends StatefulWidget {
  const LibraryRemoveSheetBody({
    super.key,
    required this.title,
    required this.lang,
    required this.dismissible,
    required this.onRemove,
    required this.onRemoved,
    required this.onCancel,
  });

  final String title;
  final Language lang;

  /// Set false while removing, so the sheet cannot be closed mid-removal.
  final ValueNotifier<bool> dismissible;
  final Future<bool> Function() onRemove;
  final VoidCallback onRemoved;
  final VoidCallback onCancel;

  @override
  State<LibraryRemoveSheetBody> createState() => _LibraryRemoveSheetBodyState();
}

class _LibraryRemoveSheetBodyState extends State<LibraryRemoveSheetBody> {
  bool _removing = false;
  String? _error;

  Future<void> _remove() async {
    if (_removing) return;
    setState(() {
      _removing = true;
      _error = null;
    });
    widget.dismissible.value = false;
    try {
      await widget.onRemove();
      if (!mounted) return;
      widget.dismissible.value = true;
      widget.onRemoved();
    } on Object {
      if (!mounted) return;
      widget.dismissible.value = true;
      setState(() {
        _removing = false;
        _error = LibraryWording.removeFailed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final titleStyle = NocheType.forScript(
      NocheType.cardTitle,
      widget.lang.script,
    ).copyWith(color: NocheColors.text);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          locale: Locale(widget.lang.code),
          style: titleStyle,
        ),
        const SizedBox(height: 8),
        NocheLtr(
          child: Semantics(
            liveRegion: _error != null,
            child: Text(
              _error ?? LibraryWording.removeBody,
              style: NocheType.body.copyWith(
                color: _error == null ? NocheColors.label : NocheColors.text,
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        NocheLtr(
          child: Row(
            children: [
              NocheOutlineButton(
                key: const Key('library-remove-cancel'),
                label: LibraryWording.cancel,
                expand: false,
                onPressed: _removing ? null : widget.onCancel,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: NochePrimaryButton(
                  key: const Key('library-remove-confirm'),
                  label: LibraryWording.removeButton,
                  small: true,
                  onPressed: _removing ? null : () => unawaited(_remove()),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
