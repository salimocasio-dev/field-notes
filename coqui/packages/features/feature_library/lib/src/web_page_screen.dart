/// The screen the "Web page" tile opens: one field for the page's address.
library;

import 'package:coqui_contracts/coqui_contracts.dart'
    hide ImportFilePicker, PickedImportFile;
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_library/src/entry_screen.dart';
import 'package:feature_library/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Full-screen input for a web address. It pops the text as typed; the import
/// screen checks it.
class WebPageScreen extends StatefulWidget {
  const WebPageScreen({super.key, required this.language});

  final Language language;

  @override
  State<WebPageScreen> createState() => _WebPageScreenState();
}

class _WebPageScreenState extends State<WebPageScreen> {
  final _addressController = TextEditingController();
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _addressController.addListener(_onAddressChanged);
  }

  void _onAddressChanged() {
    final next = _addressController.text.trim().isNotEmpty;
    if (next != _hasText) {
      setState(() => _hasText = next);
    }
  }

  @override
  void dispose() {
    _addressController.removeListener(_onAddressChanged);
    _addressController.dispose();
    super.dispose();
  }

  void _submit() {
    final address = _addressController.text;
    if (address.trim().isEmpty) return;
    Navigator.of(context).pop<String>(address);
  }

  @override
  Widget build(BuildContext context) {
    return EntryScreen(
      language: widget.language,
      title: LibraryWording.webPageScreenTitle,
      buttonLabel: LibraryWording.webPageAddButton,
      onSubmit: _hasText ? _submit : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _addressController,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _submit(),
            autocorrect: false,
            enableSuggestions: false,
            cursorColor: NocheColors.next,
            // A web address reads left to right in every course.
            textDirection: TextDirection.ltr,
            style: entryFieldStyle(NocheType.body, NocheColors.text),
            decoration: entryDecoration(
              labelText: LibraryWording.webPageAddressLabel,
              hintText: LibraryWording.webPageAddressHint,
            ),
          ),
        ],
      ),
    );
  }
}
