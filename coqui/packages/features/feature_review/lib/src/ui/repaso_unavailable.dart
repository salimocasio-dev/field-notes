import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_review/src/wording.dart';
import 'package:material_ui/material_ui.dart';

class RepasoUnavailable extends StatelessWidget {
  const RepasoUnavailable({super.key, required this.services});

  final Services services;

  @override
  Widget build(BuildContext context) => NocheLessonFrame(
    textDirection: services.course.language.uiTextDirection,
    script: services.course.language.script,
    locale: services.course.language.uiLocale,
    onClose: services.nav.back,
    showSound: false,
    overlay: Positioned.fill(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            RepasoStrings.unavailable,
            style: NocheType.bodyLarge.copyWith(color: NocheColors.text),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    ),
  );
}
