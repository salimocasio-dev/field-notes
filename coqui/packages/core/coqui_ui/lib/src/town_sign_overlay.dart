/// Crisp Noche-typography sign overlay positioned over pixel scene anchors.
library;

import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/src/noche_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Computes the uniform fitted screen rectangle for a sign anchor at logical
/// scene coordinates ([x], [y], [w], [h]) inside [viewportSize].
Rect townSignRectFor({
  required double x,
  required double y,
  required double w,
  required double h,
  required int sceneWidth,
  required int sceneHeight,
  required Size viewportSize,
}) {
  assert(
    sceneWidth > 0 && sceneHeight > 0,
    'sceneWidth and sceneHeight must be positive.',
  );
  final s = math.min(
    viewportSize.width / sceneWidth,
    viewportSize.height / sceneHeight,
  );
  final displayW = sceneWidth * s;
  final displayH = sceneHeight * s;
  final offsetX = (viewportSize.width - displayW) / 2;
  final offsetY = (viewportSize.height - displayH) / 2;
  return Rect.fromLTWH(offsetX + x * s, offsetY + y * s, w * s, h * s);
}

/// One crisp text sign placed at logical scene coordinates.
@immutable
class TownSignPlacement {
  const TownSignPlacement({
    required this.id,
    required this.text,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    this.surfaceColor,
    this.textColor,
    this.borderColor,
    this.semanticLabel,
  });

  /// Creates a placement from a contract [TownSignAnchor] and resolved [text].
  ///
  /// Deprecated: build a [TownSignPlacement] directly; removed in the final
  /// step that drops `coqui_contracts`.
  factory TownSignPlacement.fromAnchor(
    TownSignAnchor anchor, {
    required String text,
    Color? surfaceColor,
    Color? textColor,
    Color? borderColor,
    String? semanticLabel,
  }) => TownSignPlacement(
    id: anchor.id,
    text: text,
    x: anchor.x,
    y: anchor.y,
    w: anchor.w,
    h: anchor.h,
    surfaceColor: surfaceColor,
    textColor: textColor,
    borderColor: borderColor,
    semanticLabel: semanticLabel,
  );

  final String id;
  final String text;
  final double x;
  final double y;
  final double w;
  final double h;
  final Color? surfaceColor;
  final Color? textColor;
  final Color? borderColor;
  final String? semanticLabel;
}

/// Renders crisp [NocheType.forScript] text over pixel sign anchors without
/// mirroring physical scene coordinates in RTL.
class TownSignOverlay extends StatelessWidget {
  const TownSignOverlay({
    super.key,
    required this.sceneWidth,
    required this.sceneHeight,
    required this.signs,
    this.languageDirection,
    this.textDirection,
    this.script = 'Latn',
    this.locale,
    this.showSignPlate = true,
    this.child,
  }) : assert(
         sceneWidth > 0 && sceneHeight > 0,
         'sceneWidth and sceneHeight must be positive.',
       ),
       assert(
         languageDirection == null || textDirection == null,
         'Pass either languageDirection or textDirection, not both.',
       );

  /// Maps contract [anchors] whose `textKey` has a non-empty entry in
  /// [signTexts] into [TownSignPlacement] overlays.
  ///
  /// Deprecated: build [TownSignPlacement]s directly and use the plain
  /// constructor; removed in the final step that drops `coqui_contracts`.
  factory TownSignOverlay.fromAnchors({
    Key? key,
    required int sceneWidth,
    required int sceneHeight,
    required List<TownSignAnchor> anchors,
    required Map<String, String> signTexts,
    LanguageDirection? languageDirection,
    TextDirection? textDirection,
    String script = 'Latn',
    Locale? locale,
    bool showSignPlate = true,
    Widget? child,
  }) {
    final placements = <TownSignPlacement>[
      for (final anchor in anchors)
        if ((signTexts[anchor.textKey] ?? '').isNotEmpty)
          TownSignPlacement.fromAnchor(
            anchor,
            text: signTexts[anchor.textKey]!,
          ),
    ];
    return TownSignOverlay(
      key: key,
      sceneWidth: sceneWidth,
      sceneHeight: sceneHeight,
      signs: placements,
      languageDirection: languageDirection,
      textDirection: textDirection,
      script: script,
      locale: locale,
      showSignPlate: showSignPlate,
      child: child,
    );
  }

  final int sceneWidth;
  final int sceneHeight;
  final List<TownSignPlacement> signs;

  /// Deprecated: pass [textDirection]; removed once feature_town moves.
  final LanguageDirection? languageDirection;
  final TextDirection? textDirection;
  final String script;
  final Locale? locale;
  final bool showSignPlate;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final resolvedDir =
        textDirection ??
        switch (languageDirection) {
          LanguageDirection.rtl => TextDirection.rtl,
          LanguageDirection.ltr => TextDirection.ltr,
          null => Directionality.maybeOf(context) ?? TextDirection.ltr,
        };

    return LayoutBuilder(
      builder: (context, constraints) {
        final availW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : sceneWidth.toDouble();
        final availH = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : sceneHeight.toDouble();
        final scale = math.min(availW / sceneWidth, availH / sceneHeight);
        final displayW = sceneWidth * scale;
        final displayH = sceneHeight * scale;
        final offsetX = (availW - displayW) / 2;
        final offsetY = (availH - displayH) / 2;

        return SizedBox(
          width: availW,
          height: availH,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ?child,
                for (final sign in signs)
                  _buildSign(
                    sign: sign,
                    start: offsetX + sign.x * scale,
                    top: offsetY + sign.y * scale,
                    width: sign.w * scale,
                    height: sign.h * scale,
                    resolvedDir: resolvedDir,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSign({
    required TownSignPlacement sign,
    required double start,
    required double top,
    required double width,
    required double height,
    required TextDirection resolvedDir,
  }) {
    final horizontalPad = math.min(6.0, math.max(0.0, width * 0.08));
    final labelWidget = Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.center,
        child: Text(
          sign.text,
          maxLines: 1,
          softWrap: false,
          textDirection: resolvedDir,
          textAlign: TextAlign.center,
          locale: locale,
          style: NocheType.forScript(
            NocheType.rowTitle,
            script,
          ).copyWith(color: sign.textColor ?? NocheColors.text),
        ),
      ),
    );

    final inner = Padding(
      padding: EdgeInsetsDirectional.symmetric(horizontal: horizontalPad),
      child: labelWidget,
    );

    final plate = showSignPlate
        ? DecoratedBox(
            decoration: BoxDecoration(
              color: sign.surfaceColor ?? NocheColors.panel,
              border: Border.all(
                color: sign.borderColor ?? NocheColors.line,
                width: 1,
              ),
              borderRadius: BorderRadius.circular(6),
            ),
            child: inner,
          )
        : inner;

    return PositionedDirectional(
      start: start,
      top: top,
      width: width,
      height: height,
      child: IgnorePointer(
        child: Semantics(
          label: sign.semanticLabel ?? sign.text,
          readOnly: true,
          child: ExcludeSemantics(
            child: Directionality(textDirection: resolvedDir, child: plate),
          ),
        ),
      ),
    );
  }
}
