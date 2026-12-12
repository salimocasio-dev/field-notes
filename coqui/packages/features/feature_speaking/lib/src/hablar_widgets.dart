import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_speaking/src/call_plan.dart';
import 'package:feature_speaking/src/call_widgets.dart';
import 'package:feature_speaking/src/wording.dart';
import 'package:material_ui/material_ui.dart';

final _number = NocheType.bigNumber
    .apply(fontSizeFactor: .75)
    .copyWith(height: 52 / 48, color: NocheColors.text);
final _label = NocheType.labelStrong.copyWith(
  height: 16 / 12,
  color: NocheColors.label,
);

class SpeakingGate extends StatelessWidget {
  const SpeakingGate(this.count, this.partner, {super.key});
  final int count;
  final String partner;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 64,
        height: 64,
        alignment: AlignmentDirectional.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: NocheColors.panel,
          border: Border.all(color: NocheColors.line),
        ),
        child: NocheIcon(NocheIcons.lock, size: 24, color: NocheColors.label),
      ),
      const SizedBox(height: 24),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          SpeakWording.countOf(count, CallPlan.minimum),
          style: _number,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        SpeakWording.wordsYouCanSay,
        textAlign: TextAlign.center,
        style: NocheType.row.copyWith(color: NocheColors.label),
      ),
      const SizedBox(height: 24),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 12,
            child: ColoredBox(
              color: NocheColors.line,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FractionallySizedBox(
                  widthFactor: count / CallPlan.minimum,
                  child: DecoratedBox(
                    key: const Key('speaking-progress'),
                    decoration: BoxDecoration(
                      color: NocheColors.text,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 24),
      Text(
        SpeakWording.afterUnlock(partner),
        textAlign: TextAlign.center,
        style: NocheType.row.copyWith(color: NocheColors.text),
      ),
    ],
  );
}

class SpeakingDashboard extends StatelessWidget {
  const SpeakingDashboard({
    super.key,
    required this.plan,
    required this.words,
    required this.language,
    required this.empty,
    required this.onWords,
  });
  final CallPlan plan;
  final List<String> words;
  final Language language;
  final bool empty;
  final VoidCallback onWords;

  Widget _tile(String label, int count) => Expanded(
    child: NocheCard(
      onPressed: onWords,
      semanticLabel: '$label, $count',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label.toUpperCase(), style: _label),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('$count', style: _number),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final title = empty ? SpeakWording.review : SpeakWording.nextReview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _tile(SpeakWording.speaking, plan.speaking.length),
            const SizedBox(width: 12),
            _tile(SpeakWording.listening, plan.listeningCount),
          ],
        ),
        const SizedBox(height: 12),
        NocheCard(
          key: const Key('speak-next-call-card'),
          onPressed: onWords,
          semanticLabel:
              '$title, ${words.length} ${SpeakWording.words(words.length)}',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title.toUpperCase(), style: _label),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${words.length}',
                        style: _number
                            .apply(fontSizeFactor: 2 / 3)
                            .copyWith(height: 1.25),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    SpeakWording.words(words.length),
                    style: NocheType.rowTitle.copyWith(
                      color: NocheColors.label,
                    ),
                  ),
                ],
              ),
              if (words.isNotEmpty) ...[
                const SizedBox(height: 12),
                _WordRow(words, language),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _WordRow extends StatefulWidget {
  const _WordRow(this.words, this.language);
  final List<String> words;
  final Language language;

  @override
  State<_WordRow> createState() => _WordRowState();
}

class _WordRowState extends State<_WordRow> {
  bool _more = false;
  bool _update(ScrollMetrics m) {
    final more = m.extentAfter > 0;
    if (more != _more) setState(() => _more = more);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final dir = Directionality.of(context);
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _update(n.metrics),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) => _update(n.metrics),
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) => LinearGradient(
            begin: AlignmentDirectional.centerStart,
            end: AlignmentDirectional.centerEnd,
            stops: const [.78, 1],
            colors: [
              NocheColors.text,
              NocheColors.text.withValues(alpha: _more ? 0 : 1),
            ],
          ).createShader(rect, textDirection: dir),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (index, word) in widget.words.indexed) ...[
                  if (index > 0) const SizedBox(width: 8),
                  CallWord(word, widget.language),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The one primary action above the raised Town tab.
class HablarAction extends StatelessWidget {
  const HablarAction({
    super.key,
    required this.text,
    required this.onPressed,
    this.call = false,
  });
  final String text;
  final VoidCallback onPressed;
  final bool call;

  @override
  Widget build(BuildContext context) => Pressable(
    semanticLabel: text,
    onPressed: onPressed,
    rimRadius: BorderRadius.circular(NocheSize.primaryRadius),
    builder: (context, _) => Container(
      constraints: const BoxConstraints(minHeight: NocheSize.primaryHeight),
      decoration: BoxDecoration(
        color: NocheColors.next,
        borderRadius: BorderRadius.circular(NocheSize.primaryRadius),
      ),
      padding: const EdgeInsetsDirectional.symmetric(
        vertical: 10,
        horizontal: 16,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (call) ...[
            const Icon(
              Icons.phone_outlined,
              size: 20,
              color: NocheColors.onAccent,
            ),
            const SizedBox(width: 10),
          ],
          Flexible(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: NocheType.primarySmall.copyWith(
                color: NocheColors.onAccent,
              ),
            ),
          ),
          if (!call) ...[
            const SizedBox(width: 10),
            const Icon(
              Icons.arrow_forward,
              size: 20,
              color: NocheColors.onAccent,
            ),
          ],
        ],
      ),
    ),
  );
}
