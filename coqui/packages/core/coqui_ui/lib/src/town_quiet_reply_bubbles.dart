/// Two-step target-language reply bubbles for Quiet mode in Town.
library;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/src/noche_icons.dart';
import 'package:coqui_ui/src/noche_tokens.dart';
import 'package:coqui_ui/src/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// One target-language choice rendered inside [TownQuietReplyBubbles].
@immutable
class TownQuietReplyChoice {
  const TownQuietReplyChoice({
    required this.id,
    required this.text,
    this.clipId,
    this.semanticLabel,
  });

  /// Creates a choice from a contract [TownPromptOption].
  ///
  /// Deprecated: use the plain [TownQuietReplyChoice.new] constructor; removed
  /// once feature_town moves.
  factory TownQuietReplyChoice.fromPromptOption(TownPromptOption option) =>
      TownQuietReplyChoice(
        id: option.id,
        text: option.label,
        clipId: option.clipId,
      );

  final String id;
  final String text;
  final String? clipId;
  final String? semanticLabel;
}

/// Renders 2 to 3 target-language-only reply bubbles with two-step selection:
/// first tap previews audio and arms the choice; second tap confirms it.
class TownQuietReplyBubbles extends StatefulWidget {
  const TownQuietReplyBubbles({
    super.key,
    required this.choices,
    required this.onPreview,
    required this.onConfirm,
    this.initialPreviewedId,
    this.playingId,
    this.languageDirection,
    this.textDirection,
    this.script = 'Latn',
    this.locale,
    this.semanticLabel,
  }) : _controlled = false,
       previewedId = null,
       assert(
         choices.length >= 2 && choices.length <= 3,
         'TownQuietReplyBubbles requires 2 or 3 choices.',
       ),
       assert(
         languageDirection == null || textDirection == null,
         'Pass either languageDirection or textDirection, not both.',
       );

  /// Controlled variant where the parent owns [previewedId] (including reset).
  const TownQuietReplyBubbles.controlled({
    super.key,
    required this.choices,
    required this.previewedId,
    required this.onPreview,
    required this.onConfirm,
    this.playingId,
    this.languageDirection,
    this.textDirection,
    this.script = 'Latn',
    this.locale,
    this.semanticLabel,
  }) : _controlled = true,
       initialPreviewedId = null,
       assert(
         choices.length >= 2 && choices.length <= 3,
         'TownQuietReplyBubbles requires 2 or 3 choices.',
       ),
       assert(
         languageDirection == null || textDirection == null,
         'Pass either languageDirection or textDirection, not both.',
       );

  /// Deterministic widget key for the bubble matching [id].
  static Key optionKey(String id) => ValueKey<String>('town_quiet_reply:$id');

  final List<TownQuietReplyChoice> choices;
  final ValueChanged<TownQuietReplyChoice> onPreview;
  final ValueChanged<TownQuietReplyChoice> onConfirm;
  final String? initialPreviewedId;
  final String? previewedId;
  final String? playingId;

  /// Deprecated: pass [textDirection]; removed once feature_town moves.
  final LanguageDirection? languageDirection;
  final TextDirection? textDirection;
  final String script;
  final Locale? locale;
  final String? semanticLabel;
  final bool _controlled;

  @override
  State<TownQuietReplyBubbles> createState() => _TownQuietReplyBubblesState();
}

class _TownQuietReplyBubblesState extends State<TownQuietReplyBubbles> {
  String? _internalPreviewedId;

  @override
  void initState() {
    super.initState();
    if (!widget._controlled && widget.initialPreviewedId != null) {
      final matches = widget.choices.any(
        (c) => c.id == widget.initialPreviewedId,
      );
      _internalPreviewedId = matches ? widget.initialPreviewedId : null;
    }
  }

  @override
  void didUpdateWidget(TownQuietReplyBubbles oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget._controlled && _internalPreviewedId != null) {
      final stillPresent = widget.choices.any(
        (c) => c.id == _internalPreviewedId,
      );
      if (!stillPresent) {
        _internalPreviewedId = null;
      }
    }
  }

  String? get _activePreviewedId =>
      widget._controlled ? widget.previewedId : _internalPreviewedId;

  void _handleTap(TownQuietReplyChoice choice) {
    if (choice.id == _activePreviewedId) {
      widget.onConfirm(choice);
      return;
    }
    if (!widget._controlled) {
      setState(() => _internalPreviewedId = choice.id);
    }
    widget.onPreview(choice);
  }

  @override
  Widget build(BuildContext context) {
    final resolvedDir =
        widget.textDirection ??
        switch (widget.languageDirection) {
          LanguageDirection.rtl => TextDirection.rtl,
          LanguageDirection.ltr => TextDirection.ltr,
          null => Directionality.maybeOf(context) ?? TextDirection.ltr,
        };
    final activePreviewedId = _activePreviewedId;
    final textStyle = NocheType.forScript(
      NocheType.rowTitle,
      widget.script,
    ).copyWith(color: NocheColors.text);

    return Directionality(
      textDirection: resolvedDir,
      child: Semantics(
        container: widget.semanticLabel != null,
        label: widget.semanticLabel,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < widget.choices.length; i++) ...[
              if (i > 0) const SizedBox(height: NocheSize.grid),
              _buildBubble(
                choice: widget.choices[i],
                isPreviewed: widget.choices[i].id == activePreviewedId,
                isPlaying: widget.choices[i].id == widget.playingId,
                resolvedDir: resolvedDir,
                textStyle: textStyle,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBubble({
    required TownQuietReplyChoice choice,
    required bool isPreviewed,
    required bool isPlaying,
    required TextDirection resolvedDir,
    required TextStyle textStyle,
  }) {
    final fillColor = isPreviewed
        ? NocheColors.listeningSoft
        : NocheColors.panel;
    final borderColor = isPreviewed ? NocheColors.listening : NocheColors.line;
    final borderWidth = isPreviewed ? 2.0 : 1.5;
    final startIcon = isPreviewed && isPlaying
        ? NocheIcons.headphones
        : NocheIcons.speaker;
    final startIconColor = isPreviewed
        ? NocheColors.listening
        : NocheColors.label;

    return Pressable(
      key: TownQuietReplyBubbles.optionKey(choice.id),
      onPressed: () => _handleTap(choice),
      semanticLabel: choice.semanticLabel ?? choice.text,
      selected: isPreviewed,
      builder: (context, _) => ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: NocheSize.touch,
          minHeight: NocheSize.touch,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: fillColor,
            border: Border.all(color: borderColor, width: borderWidth),
            borderRadius: BorderRadius.circular(NocheSize.tileRadius),
          ),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 14, 12),
            child: Row(
              children: [
                NocheIcon(startIcon, size: 20, color: startIconColor),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    choice.text,
                    textDirection: resolvedDir,
                    textAlign: TextAlign.start,
                    locale: widget.locale,
                    style: textStyle,
                  ),
                ),
                if (isPreviewed) ...[
                  const SizedBox(width: 12),
                  Container(
                    width: 28,
                    height: 28,
                    alignment: AlignmentDirectional.center,
                    decoration: const BoxDecoration(
                      color: NocheColors.listening,
                      shape: BoxShape.circle,
                    ),
                    child: const NocheIcon(
                      NocheIcons.check,
                      size: 16,
                      strokeWidth: 3,
                      color: NocheColors.onAccent,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
