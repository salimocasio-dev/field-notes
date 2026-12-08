import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Gives a HUD button what coqui_ui's `Pressable` does not have yet: Tab
/// reaches it, Enter and Space press it, a 2 px ring shows while it has the
/// focus, and a rim shows while the pointer is over it.
///
/// It draws the rim over [child] and never changes the size of [child].
class RoomHudFocus extends StatefulWidget {
  const RoomHudFocus({
    super.key,
    required this.onActivate,
    required this.child,
    this.circular = true,
    this.radius = 16,
    this.inset = 2,
  });

  /// Runs on Enter and Space. Null leaves the button out of the Tab order.
  final VoidCallback? onActivate;

  /// Whether the rim is a circle (else a rounded box of [radius]).
  final bool circular;
  final double radius;

  /// How far the rim sits in from the edge of [child], so it lies on the
  /// drawn disc and not on its touch box.
  final double inset;
  final Widget child;

  @override
  State<RoomHudFocus> createState() => _RoomHudFocusState();
}

class _RoomHudFocusState extends State<RoomHudFocus> {
  static const Map<ShortcutActivator, Intent> _keys = {
    SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
  };

  bool _focused = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final onActivate = widget.onActivate;
    final BoxBorder? border = _focused
        ? Border.all(color: NocheColors.next, width: 2)
        : (_hovered ? Border.all(color: NocheColors.label) : null);
    return FocusableActionDetector(
      enabled: onActivate != null,
      shortcuts: _keys,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            onActivate?.call();
            return null;
          },
        ),
      },
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      onShowHoverHighlight: (value) => setState(() => _hovered = value),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          if (border != null)
            Positioned.fill(
              child: IgnorePointer(
                child: Padding(
                  padding: EdgeInsets.all(widget.inset),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: widget.circular
                          ? BoxShape.circle
                          : BoxShape.rectangle,
                      borderRadius: widget.circular
                          ? null
                          : BorderRadius.circular(widget.radius),
                      border: border,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
