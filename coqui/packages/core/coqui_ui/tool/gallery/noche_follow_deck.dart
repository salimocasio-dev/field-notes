/// [NocheFollowDeck] gallery page: an interactive deck of three slots, each a
/// small stateful counter card, and a button to switch between them. Count up
/// in a slot, switch away and back: the count is still there, because the deck
/// keeps every slot it has shown mounted.
library;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The ids of the three slots, in deck order.
const List<String> nocheFollowDeckSlots = ['one', 'two', 'three'];

/// A counter card: its count is its state, which the deck must keep.
class NocheFollowDeckCounterCard extends StatefulWidget {
  const NocheFollowDeckCounterCard({super.key, required this.name});

  final String name;

  @override
  State<NocheFollowDeckCounterCard> createState() =>
      _NocheFollowDeckCounterCardState();
}

class _NocheFollowDeckCounterCardState
    extends State<NocheFollowDeckCounterCard> {
  int _count = 0;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsetsDirectional.all(16),
    decoration: BoxDecoration(
      color: NocheColors.lessonPanel,
      borderRadius: BorderRadius.circular(NocheSize.tileRadius),
      border: Border.all(color: NocheColors.lessonBorder, width: 1.5),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.name,
          style: NocheType.sheetTitle.copyWith(color: NocheColors.text),
        ),
        const SizedBox(height: 8),
        Text(
          'count $_count',
          style: NocheType.body.copyWith(color: NocheColors.label),
        ),
        const SizedBox(height: 12),
        Pressable(
          onPressed: () => setState(() => _count++),
          semanticLabel: 'Add one to ${widget.name}',
          builder: (context, pressed) => Container(
            height: NocheSize.touch,
            alignment: AlignmentDirectional.center,
            decoration: BoxDecoration(
              color: pressed ? NocheColors.litSentence : null,
              borderRadius: BorderRadius.circular(NocheSize.tileRadius),
              border: Border.all(color: NocheColors.text, width: 1.5),
            ),
            child: Text(
              '+1',
              style: NocheType.button.copyWith(color: NocheColors.text),
            ),
          ),
        ),
      ],
    ),
  );
}

/// The deck page: three slots and a switch button for each.
class NocheFollowDeckGalleryPage extends StatefulWidget {
  const NocheFollowDeckGalleryPage({super.key, this.initial = 'one'});

  /// The slot that shows first.
  final String initial;

  /// The key of the button that switches to slot [id].
  static ValueKey<String> switchKey(String id) =>
      ValueKey('noche_follow_deck_switch_$id');

  @override
  State<NocheFollowDeckGalleryPage> createState() =>
      _NocheFollowDeckGalleryPageState();
}

class _NocheFollowDeckGalleryPageState
    extends State<NocheFollowDeckGalleryPage> {
  late String _current = widget.initial;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: NocheColors.lessonGround,
    child: Padding(
      padding: const EdgeInsetsDirectional.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'NOCHE FOLLOW DECK · switch, count, switch back',
            textDirection: TextDirection.ltr,
            style: NocheType.label.copyWith(color: NocheColors.label),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              for (final id in nocheFollowDeckSlots) ...[
                if (id != nocheFollowDeckSlots.first) const SizedBox(width: 8),
                Expanded(
                  child: Pressable(
                    key: NocheFollowDeckGalleryPage.switchKey(id),
                    onPressed: () => setState(() => _current = id),
                    semanticLabel: 'Show $id',
                    selected: _current == id,
                    builder: (context, pressed) => Container(
                      height: NocheSize.touch,
                      alignment: AlignmentDirectional.center,
                      decoration: BoxDecoration(
                        color: _current == id
                            ? NocheColors.litSentence
                            : (pressed ? NocheColors.lessonPanel : null),
                        borderRadius: BorderRadius.circular(
                          NocheSize.tileRadius,
                        ),
                        border: Border.all(
                          color: _current == id
                              ? NocheColors.text
                              : NocheColors.lessonBorder,
                          width: 1.5,
                        ),
                      ),
                      child: Text(
                        id,
                        style: NocheType.button.copyWith(
                          color: NocheColors.text,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          NocheFollowDeck<String>(
            current: _current,
            children: {
              for (final id in nocheFollowDeckSlots)
                id: NocheFollowDeckCounterCard(name: 'slot $id'),
            },
          ),
        ],
      ),
    ),
  );
}
