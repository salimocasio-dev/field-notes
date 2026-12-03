import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_profile/src/texts.dart';
import 'package:material_ui/material_ui.dart';

/// The pre-billing Plans placeholder screen (`PlansRoute`).
///
/// Plans are hidden from Me until billing exists; if a caller or address
/// navigates directly to [PlansRoute], this screen shows a calm message with
/// the standard back header and no purchase actions.
class PlansScreen extends StatelessWidget {
  const PlansScreen({super.key, required this.services});

  final Services services;

  void _onBack() {
    services.haptics.tick();
    services.nav.back();
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);

    return ColoredBox(
      key: const Key('plans-screen'),
      color: NocheColors.ground,
      child: DefaultTextStyle.merge(
        style: NocheType.body.copyWith(color: NocheColors.text),
        child: CustomScrollView(
          key: const Key('plans-scroll'),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsetsDirectional.only(
                  top: pad.top,
                  bottom: 24 + pad.bottom,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _PlansHeader(onBack: _onBack),
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        16,
                        16,
                        16,
                        0,
                      ),
                      child: NocheCard(
                        key: const Key('plans-unavailable-card'),
                        padding: const EdgeInsetsDirectional.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              plansUnavailableTitle,
                              style: NocheType.sheetTitle.copyWith(
                                color: NocheColors.text,
                              ),
                            ),
                            const SizedBox(height: NocheSize.grid),
                            Text(
                              plansUnavailableBody,
                              style: NocheType.bodyLarge.copyWith(
                                color: NocheColors.label,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlansHeader extends StatelessWidget {
  const _PlansHeader({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(8, 0, 16, 0),
        child: Row(
          children: [
            Pressable(
              key: const Key('plans-back'),
              onPressed: onBack,
              semanticLabel: plansBackLabel,
              disc: true,
              builder: (context, _) => const SizedBox(
                width: NocheSize.touch,
                height: NocheSize.touch,
                child: Center(
                  child: NocheIcon(
                    NocheIcons.back,
                    size: 24,
                    color: NocheColors.text,
                  ),
                ),
              ),
            ),
            const SizedBox(width: NocheSize.grid),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  plansTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NocheType.pageTitle.copyWith(color: NocheColors.text),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
