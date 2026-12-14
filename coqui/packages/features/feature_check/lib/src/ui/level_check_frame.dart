import 'package:material_ui/material_ui.dart';

/// Centers a full-height body inside the Level Check's Noche screen.
class LevelCheckFrame extends StatelessWidget {
  const LevelCheckFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: SizedBox.expand(child: child),
      ),
    );
  }
}
