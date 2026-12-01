/// The screen the "YouTube video" tile opens: one field for a YouTube link.
library;

import 'package:coqui_contracts/coqui_contracts.dart'
    hide ImportFilePicker, PickedImportFile;
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_library/src/entry_screen.dart';
import 'package:feature_library/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Full-screen input for a YouTube link. A link [youTubeVideoId] reads pops the
/// video id; anything else shows one plain line and the screen stays.
class YouTubeLinkScreen extends StatefulWidget {
  const YouTubeLinkScreen({super.key, required this.language});

  final Language language;

  @override
  State<YouTubeLinkScreen> createState() => _YouTubeLinkScreenState();
}

class _YouTubeLinkScreenState extends State<YouTubeLinkScreen> {
  final _linkController = TextEditingController();
  bool _hasText = false;
  bool _refused = false;

  @override
  void initState() {
    super.initState();
    _linkController.addListener(_onLinkChanged);
  }

  void _onLinkChanged() {
    final next = _linkController.text.trim().isNotEmpty;
    if (next != _hasText || _refused) {
      setState(() {
        _hasText = next;
        _refused = false;
      });
    }
  }

  @override
  void dispose() {
    _linkController.removeListener(_onLinkChanged);
    _linkController.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _linkController.text;
    if (text.trim().isEmpty) return;
    final id = youTubeVideoId(text);
    if (id == null) {
      setState(() => _refused = true);
      return;
    }
    Navigator.of(context).pop<String>(id);
  }

  @override
  Widget build(BuildContext context) {
    return EntryScreen(
      language: widget.language,
      title: LibraryWording.youTubeScreenTitle,
      buttonLabel: LibraryWording.youTubeWatchButton,
      onSubmit: _hasText ? _submit : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _linkController,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _submit(),
            autocorrect: false,
            enableSuggestions: false,
            cursorColor: NocheColors.next,
            // A web link reads left to right in every course.
            textDirection: TextDirection.ltr,
            style: entryFieldStyle(NocheType.body, NocheColors.text),
            decoration: entryDecoration(
              labelText: LibraryWording.youTubeLinkLabel,
              hintText: LibraryWording.youTubeLinkHint,
            ),
          ),
          if (_refused) ...[
            const SizedBox(height: 12),
            Text(
              LibraryWording.errorYouTubeLink,
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            ),
          ],
        ],
      ),
    );
  }
}
