import 'package:material_ui/material_ui.dart';

/// Centers a full-height body inside the Level Check's Noche screen.
class LevelCheckFrame extends StatelessWidget {
  const LevelCheckFrame({super.key, required this.child, this.maxWidth = 720});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: SizedBox.expand(child: child),
      ),
    );
  }
}
