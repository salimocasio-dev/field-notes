/// The frame of the two full-screen inputs of the importer, "Paste text" and
/// "Web page": a close button and a title, the fields, and one orange button.
library;

import 'package:coqui_contracts/coqui_contracts.dart'
    hide ImportFilePicker, PickedImportFile;
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_library/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// The text style of a field or of its label and hint.
TextStyle entryFieldStyle(TextStyle base, Color color) =>
    base.copyWith(color: color, textBaseline: TextBaseline.alphabetic);

/// The Noche look of an input field.
InputDecoration entryDecoration({
  String? labelText,
  String? hintText,
  bool alignLabelWithHint = false,
  EdgeInsetsGeometry contentPadding = const EdgeInsetsDirectional.symmetric(
    horizontal: 16,
    vertical: 14,
  ),
}) {
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(NocheSize.tileRadius),
    borderSide: const BorderSide(color: NocheColors.line),
  );
  return InputDecoration(
    filled: true,
    fillColor: NocheColors.panel,
    labelText: labelText,
    labelStyle: entryFieldStyle(NocheType.body, NocheColors.label),
    floatingLabelStyle: entryFieldStyle(NocheType.label, NocheColors.text),
    hintText: hintText,
    hintStyle: entryFieldStyle(NocheType.body, NocheColors.label),
    alignLabelWithHint: alignLabelWithHint,
    contentPadding: contentPadding,
    border: border,
    enabledBorder: border,
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(NocheSize.tileRadius),
      borderSide: const BorderSide(color: NocheColors.text),
    ),
  );
}

/// A full-screen input: [child] holds the fields; the orange button is off
/// while [onSubmit] is null.
class EntryScreen extends StatelessWidget {
  const EntryScreen({
    super.key,
    required this.language,
    required this.title,
    required this.buttonLabel,
    required this.onSubmit,
    required this.child,
  });

  final Language language;
  final String title;
  final String buttonLabel;
  final VoidCallback? onSubmit;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: language.direction == LanguageDirection.rtl
          ? TextDirection.rtl
          : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: NocheColors.ground,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 64,
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(4, 0, 16, 0),
                  child: Row(
                    children: [
                      Pressable(
                        onPressed: () => Navigator.of(context).pop(),
                        semanticLabel: LibraryWording.importClose,
                        disc: true,
                        builder: (context, _) => const SizedBox(
                          width: NocheSize.touch,
                          height: NocheSize.touch,
                          child: Center(
                            child: NocheIcon(
                              NocheIcons.close,
                              size: 24,
                              strokeWidth: 2.4,
                              color: NocheColors.text,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NocheType.pageTitle.copyWith(
                              color: NocheColors.text,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 12),
                  child: child,
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 24),
                child: NochePrimaryButton(
                  label: buttonLabel,
                  small: true,
                  onPressed: onSubmit,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
