import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:material_ui/material_ui.dart';

const readingPassageFadeHeight = 24.0;

/// The independently scrollable content beside or above the question dock.
class ReadingPassageView extends StatefulWidget {
  const ReadingPassageView({
    super.key,
    required this.task,
    required this.activePassageIndex,
    required this.onPassageChanged,
    this.example,
    this.passage,
  });

  final CheckTask task;
  final int activePassageIndex;
  final ValueChanged<int> onPassageChanged;
  final Widget? example;
  final Widget? passage;

  @override
  State<ReadingPassageView> createState() => _ReadingPassageViewState();
}

class _ReadingPassageViewState extends State<ReadingPassageView> {
  bool _hasMoreBelow = false;

  bool _onScrollNotification(Notification notification) {
    // Metrics notifications also cover the first layout and changes to the
    // viewport or passage height without a scroll gesture.
    final metrics = switch (notification) {
      ScrollMetricsNotification(depth: 0, :final metrics) => metrics,
      ScrollNotification(depth: 0, :final metrics) => metrics,
      _ => null,
    };
    if (metrics != null) {
      final hasMoreBelow = metrics.extentAfter > 0;
      if (hasMoreBelow != _hasMoreBelow) {
        setState(() => _hasMoreBelow = hasMoreBelow);
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    return Stack(
      fit: StackFit.expand,
      children: [
        NotificationListener<Notification>(
          onNotification: _onScrollNotification,
          child: ReadingScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  task.instructions,
                  style: NocheType.bodyLarge.copyWith(
                    color: NocheColors.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (widget.example != null) ...[
                  const SizedBox(height: 10),
                  widget.example!,
                ],
                if (task.passages.length > 1) ...[
                  const SizedBox(height: 10),
                  NocheSegmented<int>(
                    // Update the thumb and the selected label in one frame.
                    key: ValueKey((task.id, widget.activePassageIndex)),
                    role: NocheSegmentedRole.tabList,
                    backgroundColor: NocheColors.chip,
                    padding: const EdgeInsetsDirectional.all(3),
                    selected: widget.activePassageIndex,
                    options: [
                      for (var i = 0; i < task.passages.length; i++)
                        _passageTab(i, task.passages[i].title),
                    ],
                    onChanged: widget.onPassageChanged,
                  ),
                ],
                if (widget.passage != null) ...[
                  const SizedBox(height: 12),
                  widget.passage!,
                ],
              ],
            ),
          ),
        ),
        if (_hasMoreBelow)
          PositionedDirectional(
            start: 0,
            end: 0,
            bottom: 0,
            height: readingPassageFadeHeight,
            child: IgnorePointer(
              child: DecoratedBox(
                key: const Key('check-reading-passage-fade'),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: AlignmentDirectional.topCenter,
                    end: AlignmentDirectional.bottomCenter,
                    colors: [
                      NocheColors.ground.withValues(alpha: 0),
                      NocheColors.ground,
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  NocheSegmentOption<int> _passageTab(int index, String? title) {
    final label = title == null || title.isEmpty ? '${index + 1}' : title;
    if (widget.task.passages.length < 5) {
      return NocheSegmentOption(value: index, label: label);
    }
    // The standard label's padding takes up a quarter of a five-tab slot
    // on a phone. Use the full target width for these labels.
    return NocheSegmentOption(
      value: index,
      semanticLabel: label,
      builder: (context, color, selected) => Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 3),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: (selected ? NocheType.buttonStrong : NocheType.button)
                .copyWith(color: color),
          ),
        ),
      ),
    );
  }
}

/// Reading panes start at zero when their task, passage, or item changes.
/// Their offsets belong to the mounted pane and are never stored by the route.
class ReadingScrollView extends StatefulWidget {
  const ReadingScrollView({
    super.key,
    required this.padding,
    required this.child,
  });

  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  State<ReadingScrollView> createState() => _ReadingScrollViewState();
}

class _ReadingScrollViewState extends State<ReadingScrollView> {
  final _controller = ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: _controller,
    primary: false,
    padding: widget.padding,
    child: widget.child,
  );
}
