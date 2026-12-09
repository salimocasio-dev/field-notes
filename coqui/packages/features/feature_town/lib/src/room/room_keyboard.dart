import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The room's keys: R says the last line again, M opens the map, Q and E turn
/// the corner where the room can turn, and Esc closes what is open.
class RoomKeyboard extends StatelessWidget {
  const RoomKeyboard({
    super.key,
    required this.onReplay,
    required this.onEscape,
    required this.child,
    this.onOpenMap,
    this.onTurn,
  });

  /// Says the last line again. The caption's replay button runs the same.
  final VoidCallback onReplay;

  /// Closes the open tray or word bubble; does nothing when none is open.
  final VoidCallback onEscape;

  /// Null when the room has no map to go to.
  final VoidCallback? onOpenMap;

  /// Turns the corner by a step (`-1` for Q, `1` for E); null when the room
  /// cannot turn.
  final ValueChanged<int>? onTurn;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final onTurn = this.onTurn;
    final onOpenMap = this.onOpenMap;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyR): onReplay,
        const SingleActivator(LogicalKeyboardKey.escape): onEscape,
        const SingleActivator(LogicalKeyboardKey.keyM): ?onOpenMap,
        if (onTurn != null) ...{
          const SingleActivator(LogicalKeyboardKey.keyQ): () => onTurn(-1),
          const SingleActivator(LogicalKeyboardKey.keyE): () => onTurn(1),
        },
      },
      child: Focus(autofocus: true, child: child),
    );
  }
}
