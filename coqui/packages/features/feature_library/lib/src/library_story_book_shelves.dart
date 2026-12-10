import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_library/src/library_shelf_widgets.dart';
import 'package:feature_library/src/motion.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/wording.dart';
import 'package:material_ui/material_ui.dart';

class LibraryStoriesShelf extends StatelessWidget {
  const LibraryStoriesShelf({
    super.key,
    required this.hasKeepBook,
    required this.scrollController,
    required this.canWrite,
    required this.stories,
    required this.insertingStoryId,
    required this.insertController,
    required this.insertMotion,
    required this.lang,
    required this.pictures,
    required this.storyPair,
    required this.isRead,
    required this.onGenerate,
    required this.onOpen,
    required this.onRemove,
  });

  final bool hasKeepBook;
  final ScrollController scrollController;
  final bool? canWrite;
  final List<ReadingText> stories;
  final String? insertingStoryId;
  final Animation<double> insertController;
  final NocheMotionData insertMotion;
  final Language lang;
  final PictureSource pictures;
  final ReviewPair? Function(ReadingText text) storyPair;
  final bool Function(String id) isRead;
  final VoidCallback? onGenerate;
  final ValueChanged<ReadingText>? onOpen;
  final ValueChanged<ReadingText>? onRemove;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const Key('library-stories-shelf'),
      padding: EdgeInsetsDirectional.only(start: 16, top: hasKeepBook ? 24 : 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const NocheSectionLabel(LibraryWording.storiesSection, bottomGap: 12),
          Stack(
            alignment: AlignmentDirectional.topStart,
            children: [
              const PositionedDirectional(
                start: 0,
                end: 0,
                top: 120,
                child: LibraryShelfPlank(),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: double.infinity,
                  minHeight: 132,
                ),
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context)
                      .copyWith(scrollbars: false),
                  child: SingleChildScrollView(
                    controller: scrollController,
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsetsDirectional.only(end: 16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _NewStorySlot(
                          canWrite: canWrite,
                          onPressed: onGenerate,
                        ),
                        for (final story in stories)
                          if (story.id == insertingStoryId)
                            _InsertingStoryShelfItem(
                              controller: insertController,
                              motion: insertMotion,
                              storyId: story.id,
                              child: _StoryShelfItem(
                                text: story,
                                lang: lang,
                                pair: storyPair(story),
                                pictures: pictures,
                                isRead: isRead(story.id),
                                onPressed: onOpen == null
                                    ? null
                                    : () => onOpen!(story),
                                onLongPress: null,
                              ),
                            )
                          else ...[
                            const SizedBox(width: 12),
                            _StoryShelfItem(
                              text: story,
                              lang: lang,
                              pair: storyPair(story),
                              pictures: pictures,
                              isRead: isRead(story.id),
                              onPressed: onOpen == null
                                  ? null
                                  : () => onOpen!(story),
                              onLongPress: onRemove == null
                                  ? null
                                  : () => onRemove!(story),
                            ),
                          ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class LibraryBooksShelf extends StatelessWidget {
  const LibraryBooksShelf({
    super.key,
    required this.books,
    required this.lang,
    required this.isRead,
    required this.onOpen,
    required this.onRemove,
  });

  final List<ReadingText> books;
  final Language lang;
  final bool Function(String id) isRead;
  final ValueChanged<ReadingText>? onOpen;
  final ValueChanged<ReadingText>? onRemove;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const Key('library-books-shelf'),
      padding: const EdgeInsetsDirectional.only(start: 16, top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const NocheSectionLabel(LibraryWording.booksSection, bottomGap: 12),
          if (books.isEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(0, 8, 16, 16),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: NocheLtr(
                  child: Text(
                    LibraryWording.emptyShelfBooks,
                    style: NocheType.body.copyWith(color: NocheColors.label),
                  ),
                ),
              ),
            )
          else ...[
            SizedBox(
              height: 132,
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context)
                    .copyWith(scrollbars: false),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsetsDirectional.only(end: 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < books.length; i++) ...[
                        if (i > 0) const SizedBox(width: 12),
                        _BookShelfItem(
                          book: books[i],
                          lang: lang,
                          isRead: isRead(books[i].id),
                          onPressed: onOpen == null
                              ? null
                              : () => onOpen!(books[i]),
                          onLongPress: onRemove == null
                              ? null
                              : () => onRemove!(books[i]),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const LibraryShelfPlank(),
          ],
        ],
      ),
    );
  }
}

class _DashedSlotBorderPainter extends CustomPainter {
  const _DashedSlotBorderPainter({
    required this.color,
    required this.textDirection,
  });

  static const double _strokeWidth = 1;
  static const double _dashLength = 4;
  static const double _gapLength = 3;

  final Color color;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = _strokeWidth / 2;
    final rect = Rect.fromLTWH(
      inset,
      inset,
      (size.width - _strokeWidth).clamp(0, double.infinity),
      (size.height - _strokeWidth).clamp(0, double.infinity),
    );
    const radius = BorderRadiusDirectional.only(
      topStart: Radius.circular(12),
      topEnd: Radius.circular(12),
      bottomStart: Radius.circular(2),
      bottomEnd: Radius.circular(2),
    );
    final rrect = radius.resolve(textDirection).toRRect(rect);
    final source = Path()..addRRect(rrect);
    final dashed = Path();
    for (final ui.PathMetric metric in source.computeMetrics()) {
      var dist = 0.0;
      while (dist < metric.length) {
        final next = (dist + _dashLength).clamp(0.0, metric.length);
        dashed.addPath(metric.extractPath(dist, next), Offset.zero);
        dist += _dashLength + _gapLength;
      }
    }
    canvas.drawPath(
      dashed,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = _strokeWidth,
    );
  }

  @override
  bool shouldRepaint(_DashedSlotBorderPainter old) =>
      old.color != color || old.textDirection != textDirection;
}

class _NewStorySlot extends StatefulWidget {
  const _NewStorySlot({required this.canWrite, required this.onPressed});

  /// `null` while the initial `StoryGenerator` load is pending (rendered locked
  /// and snaps directly without animation once resolved).
  final bool? canWrite;
  final VoidCallback? onPressed;

  @override
  State<_NewStorySlot> createState() => _NewStorySlotState();
}

class _NewStorySlotState extends State<_NewStorySlot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: 1.0,
  )..addStatusListener(_handleStatus);

  bool _transitioning = false;
  bool _fromOpen = false;
  bool _toOpen = false;
  NocheMotionData _activeMotion = NocheMotion.normal;

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _transitioning && mounted) {
      setState(() => _transitioning = false);
    }
  }

  @override
  void didUpdateWidget(_NewStorySlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    final prev = oldWidget.canWrite;
    final next = widget.canWrite;
    if (prev != null && next != null && prev != next) {
      if (!TickerMode.valuesOf(context).enabled) {
        _transitioning = false;
        _fromOpen = next;
        _toOpen = next;
        _controller.value = 1.0;
        return;
      }
      _activeMotion = NocheMotion.of(context);
      _fromOpen = prev;
      _toOpen = next;
      _transitioning = true;
      _controller.duration = LibraryMotion.slotFade(_activeMotion);
      _controller.forward(from: 0.0);
    } else if (prev == null && next != null) {
      _transitioning = false;
      _fromOpen = next;
      _toOpen = next;
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller
      ..removeStatusListener(_handleStatus)
      ..dispose();
    super.dispose();
  }

  Widget _buildLocked(TextDirection textDirection) => SizedBox(
    key: const Key('library-slot-locked'),
    width: 132,
    height: 120,
    child: CustomPaint(
      painter: _DashedSlotBorderPainter(
        color: NocheColors.line,
        textDirection: textDirection,
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ExcludeSemantics(
              child: NocheIcon(
                NocheIcons.lock,
                size: 22,
                color: NocheColors.label,
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: NocheLtr(
                child: Text(
                  LibraryWording.newStoryLocked,
                  textAlign: TextAlign.center,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: NocheType.bodySmall.copyWith(
                    fontWeight: FontWeight.w600,
                    color: NocheColors.text,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildOpen(TextDirection textDirection) => Pressable(
    key: const Key('library-write-story'),
    onPressed: widget.onPressed,
    semanticLabel: LibraryWording.newStoryOpen,
    builder: (context, _) => SizedBox(
      width: 132,
      height: 120,
      child: CustomPaint(
        painter: _DashedSlotBorderPainter(
          color: NocheColors.label,
          textDirection: textDirection,
        ),
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const ExcludeSemantics(
                child: NocheIcon(
                  NocheIcons.plus,
                  size: 22,
                  strokeWidth: 2.5,
                  color: NocheColors.text,
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: NocheLtr(
                  child: Text(
                    LibraryWording.newStoryOpen,
                    textAlign: TextAlign.center,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: NocheType.bodySmall.copyWith(
                      fontWeight: FontWeight.w700,
                      color: NocheColors.text,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final textDirection = Directionality.of(context);
    final isOpen = widget.canWrite ?? false;

    if (!_transitioning) {
      return SizedBox(
        width: 132,
        height: 120,
        child: isOpen
            ? Opacity(
                key: const ValueKey('library-slot-open-opacity'),
                opacity: 1.0,
                child: _buildOpen(textDirection),
              )
            : Opacity(
                key: const ValueKey('library-slot-locked-opacity'),
                opacity: 1.0,
                child: _buildLocked(textDirection),
              ),
      );
    }

    return SizedBox(
      width: 132,
      height: 120,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value.clamp(0.0, 1.0);
          final outOpacity = (1.0 - _activeMotion.exit.transform(t)).clamp(
            0.0,
            1.0,
          );
          final inOpacity = _activeMotion.enter.transform(t).clamp(0.0, 1.0);

          final lockedOpacity = _toOpen ? outOpacity : inOpacity;
          final openOpacity = _toOpen ? inOpacity : outOpacity;

          final lockedLayer = Positioned.fill(
            child: IgnorePointer(
              ignoring: _toOpen,
              child: ExcludeSemantics(
                excluding: _toOpen,
                child: Opacity(
                  key: const ValueKey('library-slot-locked-opacity'),
                  opacity: lockedOpacity,
                  child: _buildLocked(textDirection),
                ),
              ),
            ),
          );

          final openLayer = Positioned.fill(
            child: IgnorePointer(
              ignoring: !_toOpen,
              child: ExcludeSemantics(
                excluding: !_toOpen,
                child: Opacity(
                  key: const ValueKey('library-slot-open-opacity'),
                  opacity: openOpacity,
                  child: _buildOpen(textDirection),
                ),
              ),
            ),
          );

          return Stack(
            children: _fromOpen
                ? [openLayer, lockedLayer]
                : [lockedLayer, openLayer],
          );
        },
      ),
    );
  }
}

class _InsertingStoryShelfItem extends StatelessWidget {
  const _InsertingStoryShelfItem({
    required this.controller,
    required this.motion,
    required this.storyId,
    required this.child,
  });

  final Animation<double> controller;
  final NocheMotionData motion;
  final String storyId;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, builtChild) {
        final double widthFactor;
        final double opacity;
        final t = controller.value.clamp(0.0, 1.0);

        if (motion.reduced) {
          widthFactor = 1.0;
          opacity = motion.enter.transform(t).clamp(0.0, 1.0);
        } else {
          final totalUs = (LibraryMotion.shelfInsertFadeDelay + motion.move)
              .inMicroseconds
              .toDouble();
          final elapsedUs = t * totalUs;
          final moveUs = motion.move.inMicroseconds.toDouble();
          final fadeDelayUs = LibraryMotion.shelfInsertFadeDelay.inMicroseconds
              .toDouble();

          final rawWidth = moveUs <= 0
              ? 1.0
              : (elapsedUs / moveUs).clamp(0.0, 1.0);
          widthFactor = motion.travel.transform(rawWidth).clamp(0.0, 1.0);

          if (elapsedUs <= fadeDelayUs) {
            opacity = 0.0;
          } else if (moveUs <= 0) {
            opacity = 1.0;
          } else {
            final rawOpacity = ((elapsedUs - fadeDelayUs) / moveUs).clamp(
              0.0,
              1.0,
            );
            opacity = motion.enter.transform(rawOpacity).clamp(0.0, 1.0);
          }
        }

        return ClipRect(
          child: Align(
            alignment: AlignmentDirectional.topStart,
            widthFactor: widthFactor,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 12),
              child: Opacity(
                key: ValueKey('library-story-insert-opacity:$storyId'),
                opacity: opacity,
                child: builtChild,
              ),
            ),
          ),
        );
      },
      child: child,
    );
  }
}

class _StoryShelfItem extends StatelessWidget {
  const _StoryShelfItem({
    required this.text,
    required this.lang,
    required this.pair,
    required this.pictures,
    required this.isRead,
    required this.onPressed,
    required this.onLongPress,
  });

  final ReadingText text;
  final Language lang;
  final ReviewPair? pair;
  final PictureSource pictures;
  final bool isRead;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;

  static const _pictureRadius = BorderRadiusDirectional.only(
    topStart: Radius.circular(12),
    topEnd: Radius.circular(12),
    bottomStart: Radius.circular(2),
    bottomEnd: Radius.circular(2),
  );

  @override
  Widget build(BuildContext context) {
    final locale = Locale(lang.code);
    final titleStyle = NocheType.forScript(
      NocheType.button.copyWith(height: 18 / 14),
      lang.script,
    ).copyWith(color: NocheColors.text);

    final Widget visual;
    final matchedPair = pair;
    if (matchedPair != null) {
      visual = ExcludeSemantics(
        child: NocheLtr(
          child: SizedBox(
            width: 104,
            height: 120,
            child: ClipRRect(
              borderRadius: _pictureRadius,
              child: ColoredBox(
                color: NocheColors.panel,
                child: OverflowBox(
                  minWidth: 226,
                  maxWidth: 226,
                  minHeight: 120,
                  maxHeight: 120,
                  child: pictures.of(
                    PictureRef.of(matchedPair, matchedPair.yes),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    } else {
      visual = ExcludeSemantics(
        child: Container(
          width: 104,
          height: 120,
          decoration: const BoxDecoration(
            color: NocheColors.panel,
            border: Border.fromBorderSide(
              BorderSide(color: NocheColors.line, width: 1),
            ),
            borderRadius: _pictureRadius,
          ),
          alignment: AlignmentDirectional.center,
          child: const NocheIcon(
            NocheIcons.library,
            size: 28,
            color: NocheColors.label,
          ),
        ),
      );
    }

    final tileVisual = Stack(
      children: [
        visual,
        if (text.isNew)
          PositionedDirectional(
            start: 8,
            top: 8,
            child: ExcludeSemantics(
              child: Container(
                key: Key('library-story-new-tag:${text.id}'),
                height: 24,
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 8),
                alignment: AlignmentDirectional.center,
                decoration: BoxDecoration(
                  color: NocheColors.ground,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: NocheLtr(
                  child: Text(
                    LibraryWording.newStoryTag.toUpperCase(),
                    maxLines: 1,
                    softWrap: false,
                    style: NocheType.labelStrong.copyWith(
                      color: NocheColors.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (isRead)
          PositionedDirectional(
            start: 8,
            bottom: 8,
            child: ExcludeSemantics(child: LibraryReadBadge(id: text.id)),
          ),
      ],
    );

    final semanticParts = <String>[
      text.title,
      if (text.isNew) LibraryWording.newStoryTag,
      if (isRead) LibraryWording.readBadge,
    ];

    return RemovableShelfItem(
      onLongPress: onLongPress,
      child: Pressable(
        key: ValueKey('library-book:${text.id}'),
        onPressed: onPressed,
        semanticLabel: semanticParts.join(', '),
        builder: (context, _) => SizedBox(
          width: 104,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              tileVisual,
              const SizedBox(height: 20),
              Text(
                text.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                locale: locale,
                style: titleStyle,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookShelfItem extends StatelessWidget {
  const _BookShelfItem({
    required this.book,
    required this.lang,
    required this.isRead,
    required this.onPressed,
    required this.onLongPress,
  });

  final ReadingText book;
  final Language lang;
  final bool isRead;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final tall = nocheStableHash(book.id).isEven;
    final width = tall ? 96.0 : 90.0;
    final height = tall ? 132.0 : 120.0;
    final locale = Locale(lang.code);

    return RemovableShelfItem(
      onLongPress: onLongPress,
      child: Pressable(
        key: ValueKey('library-book:${book.id}'),
        onPressed: onPressed,
        semanticLabel: isRead
            ? '${book.title}, ${LibraryWording.readBadge}'
            : book.title,
        builder: (context, _) => SizedBox(
          width: width,
          height: height,
          child: Stack(
            children: [
              Positioned.fill(
                child: NocheCover(
                  bookId: book.id,
                  title: book.title,
                  size: NocheCoverSize.regular,
                  script: lang.script,
                  locale: locale,
                ),
              ),
              if (isRead)
                PositionedDirectional(
                  start: 6,
                  bottom: 6,
                  child: ExcludeSemantics(child: LibraryReadBadge(id: book.id)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
