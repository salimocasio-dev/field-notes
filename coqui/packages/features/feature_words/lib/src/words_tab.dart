/// The Noche Words tab (story N4.4, issue #104, board `Noche-Palabras.dc.html`):
/// header with language label, "Words" title and "+ Add a word" pill,
/// due-today summary card, 5-column return bar chart, Listening/Speaking/Reading
/// segmented switch, soonest-first word list with stage bars, and the review
/// or optional practice action above the tab bar.
library;

import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_words/src/add_box.dart';
import 'package:feature_words/src/clip_loop.dart';
import 'package:feature_words/src/motion.dart';
import 'package:feature_words/src/word_parts.dart'
    show
        WordImageProvider,
        WordImageUrl,
        addedGood,
        defaultWordImageUrl,
        networkWordImage,
        wordPicturePathOf;
import 'package:feature_words/src/word_sheet.dart';
import 'package:feature_words/src/wording.dart';
import 'package:feature_words/src/words_view.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit, RenderProxyBox;
import 'package:material_ui/material_ui.dart';

/// The Words tab. Reads [Services.progress], [Services.course], and
/// [Services.clock], and refreshes after every save of the store.
class WordsTab extends StatefulWidget {
  const WordsTab({
    super.key,
    required this.services,
    this.stageMax,
    this.initialSkill = WordsSkill.listening,
    this.imageUrl = defaultWordImageUrl,
    this.imageProvider = networkWordImage,
  });

  final Services services;

  /// Optional override for the maximum stage; defaults to [defaultStageMax]
  /// until request 87 lands `stageMax` on `ProgressStore`.
  final int? stageMax;

  /// Initial skill tab (defaults to [WordsSkill.listening]).
  final WordsSkill initialSkill;
  final WordImageUrl imageUrl;
  final WordImageProvider imageProvider;

  @override
  State<WordsTab> createState() => _WordsTabState();
}

class _WordsTabState extends State<WordsTab> with WidgetsBindingObserver {
  final _scroll = ScrollController();
  StreamSubscription<void>? _changes;
  WordsView? _view;
  late WordsSkill _skill = widget.initialSkill;
  NocheFollowSide _skillFollowSide = NocheFollowSide.end;

  // app.html: PALT (a drawing that a newer one has overtaken is dropped)
  int _gen = 0;
  bool _openingWord = false;
  bool _openingAdd = false;

  // Local-midnight rollover refresh.
  Timer? _midnightTimer;
  (int, int, int)? _loadedDate;

  // The notice over the list after a word is added: its words, the time it
  // went up (a new one restarts the animation), and the timer that takes it
  // down again.
  _Notice? _notice;
  int _noticeCount = 0;
  Timer? _noticeTimer;

  Services get _s => widget.services;

  (int, int, int) _localDate(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return (d.year, d.month, d.day);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _changes = _s.progress.changes.listen((_) => unawaited(_load()));
    _scheduleMidnightRefresh();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(WordsTab old) {
    super.didUpdateWidget(old);
    final a = old.services;
    final b = widget.services;
    if (!identical(a.progress, b.progress) ||
        !identical(a.course, b.course) ||
        !identical(a.clock, b.clock) ||
        old.stageMax != widget.stageMax) {
      unawaited(_changes?.cancel());
      _changes = b.progress.changes.listen((_) => unawaited(_load()));
      _scheduleMidnightRefresh();
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnightTimer?.cancel();
    unawaited(_changes?.cancel());
    _noticeTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _scheduleMidnightRefresh() {
    _midnightTimer?.cancel();
    final now = DateTime.fromMillisecondsSinceEpoch(_s.clock.nowMs());
    final nextMidnight = DateTime(now.year, now.month, now.day + 1);
    final delta = nextMidnight.difference(now);
    final wait = delta.isNegative
        ? WordsMotion.midnightMargin
        : delta + WordsMotion.midnightMargin;
    _midnightTimer = Timer(wait, _onMidnight);
  }

  void _onMidnight() {
    if (!mounted) return;
    unawaited(_load());
    _scheduleMidnightRefresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_loadedDate != _localDate(_s.clock.nowMs())) {
        unawaited(_load());
      }
      _scheduleMidnightRefresh();
    }
  }

  Future<void> _load() async {
    final my = ++_gen;
    final loadedDate = _localDate(_s.clock.nowMs());
    final view = await buildWordsView(_s, stageMax: widget.stageMax);
    if (my != _gen || !mounted) return;
    setState(() {
      _view = view;
      _loadedDate = loadedDate;
      if (!view.tracksReading && _skill == WordsSkill.reading) {
        _skill = WordsSkill.listening;
      }
    });
  }

  // app.html: palabra
  Future<void> _openWord(String w) async {
    _s.haptics.tick();
    final r = _s.progress.word(w);
    if (r == null || _openingWord) return;
    _openingWord = true;
    try {
      unawaited(_s.clips.stop()); // paraLeer()
      stopPhoneVoice(_s.phoneVoice);
      final picturePath = wordPicturePathOf(_s.course, w);
      final lines = await _s.course.linesWith(w, playedStories(_s));
      if (!mounted) return;
      final sheet = WordSheet(
        services: _s,
        record: r,
        picturePath: picturePath,
        imageUrl: widget.imageUrl,
        imageProvider: widget.imageProvider,
        lines: lines,
        stageMax: _view?.stageMax ?? widget.stageMax ?? defaultStageMax,
      );
      await showNocheSheet<void>(context, title: r.w, builder: sheet.build);
      sheet.closed();
    } finally {
      _openingWord = false;
    }
  }

  Future<void> _openAddBox() async {
    if (!_s.progress.supportsAddedWords || _openingAdd) return;
    _s.haptics.tick();
    _openingAdd = true;
    String? added;
    String? see;
    try {
      await showNocheSheet<void>(
        context,
        title: WordsWording.addSheetTitle,
        builder: (context, close) => AddBoxSheetBody(
          services: _s,
          close: close,
          onAdded: (word) {
            added = word;
            _showListening();
          },
          onSee: (word) => see = word,
          imageUrl: widget.imageUrl,
          imageProvider: widget.imageProvider,
        ),
      );
    } finally {
      _openingAdd = false;
    }
    if (!mounted) return;
    final addedWord = added;
    if (addedWord != null) {
      _showNotice(addedWord);
    }
    final seeWord = see;
    if (seeWord != null && mounted) await _openWord(seeWord);
  }

  /// The Listening tab: where a word added to Repaso shows.
  void _showListening() {
    if (_skill == WordsSkill.listening) return;
    setState(() {
      _skillFollowSide = WordsMotion.skillFollowSide(
        from: _skill,
        to: WordsSkill.listening,
      );
      _skill = WordsSkill.listening;
    });
  }

  /// Says what happened to [word], from the view as it stands now: it is in
  /// Repaso and comes back today only when the view really has it due today.
  void _showNotice(String word) {
    // A fresh view, not `_view`: a later save may have made a load give way.
    final v = buildWordsViewSync(_s, stageMax: widget.stageMax);
    final key = addedWordKey(word);
    final row = [
      for (final e in v.listening.rows)
        if (addedWordKey(e.record.w) == key) e,
    ];
    final entry = row.isEmpty ? null : row.first;
    final today = entry != null && entry.bucket == DueBucket.today;
    final shown = entry?.record.w ?? word;
    final String tail;
    if (today) {
      tail = WordsWording.noticeInReviewTail;
    } else {
      final serving = ServingView(_s.course, _s.progress);
      final story = !serving.canServe(shown) && serving.returnsInStory(shown);
      tail =
          WordsWording.noticeInWordsTail +
          (story ? WordsWording.noticeStoryTail : '');
    }
    _noticeTimer?.cancel();
    setState(() => _notice = _Notice(++_noticeCount, shown, tail));
    _noticeTimer = Timer(WordsMotion.noticeHold, () {
      if (mounted) setState(() => _notice = null);
    });
  }

  void _selectSkill(WordsSkill skill) {
    if (skill == _skill) return;
    _s.haptics.tick();
    setState(() {
      _skillFollowSide = WordsMotion.skillFollowSide(from: _skill, to: skill);
      _skill = skill;
    });
  }

  void _review({bool practice = false}) {
    _s.haptics.tick();
    _s.nav.go(ReviewRoute(practice: practice));
  }

  Widget? _reviewAction(WordsView v, WordsSkill skill) {
    if (v.hasReviewDue) {
      return NochePrimaryButton(
        key: const Key('words-review-button'),
        label: WordsWording.startReview,
        onPressed: _review,
      );
    }
    if (!v.hasReviewWords || skill == WordsSkill.speaking) return null;
    return NochePrimaryButton(
      key: const Key('words-practice-button'),
      label: WordsWording.practiceNow,
      onPressed: () => _review(practice: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    final v = _view;
    final lang = _s.course.language;
    final textDirection = lang.direction == LanguageDirection.rtl
        ? TextDirection.rtl
        : TextDirection.ltr;
    final courseLocale = Locale(lang.code);
    final pad = MediaQuery.paddingOf(context);

    return Directionality(
      textDirection: textDirection,
      child: ColoredBox(
        key: const Key('words-tab'),
        color: NocheColors.ground,
        child: DefaultTextStyle.merge(
          style: NocheType.body.copyWith(color: NocheColors.text),
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              top: pad.top,
              bottom: NocheSize.aboveTabBar + pad.bottom,
            ),
            child: v == null
                ? const SizedBox.shrink()
                : _buildContent(v, lang, courseLocale),
          ),
        ),
      ),
    );
  }

  Widget _buildContent(WordsView v, Language lang, Locale courseLocale) {
    final effectiveSkill = (!v.tracksReading && _skill == WordsSkill.reading)
        ? WordsSkill.listening
        : _skill;
    final skillView = v.of(effectiveSkill);
    final b = skillView.buckets;
    final dueLabel = WordsWording.dueTodayLabel(skillView.dueToday);
    final canTapDueCard =
        effectiveSkill == WordsSkill.listening &&
        v.hasReviewDue &&
        skillView.dueToday > 0;
    final chartHeading = WordsWording.chartHeading(skillView.totalWords);
    final chartSemanticLabel = WordsWording.chartSemanticLabel(
      today: b.today,
      tomorrow: b.tomorrow,
      threeDays: b.threeDays,
      thisWeek: b.thisWeek,
      later: b.later,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomScrollView(
                  controller: _scroll,
                  slivers: [
                    SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _WordsHeader(
                            languageName: lang.englishName,
                            title: WordsWording.screenTitleFor(lang),
                            script: lang.script,
                            locale: courseLocale,
                            onAddTap: _s.progress.supportsAddedWords
                                ? _openAddBox
                                : null,
                          ),
                          Padding(
                            padding: const EdgeInsetsDirectional.symmetric(
                              horizontal: 16,
                            ),
                            child: NocheCard(
                              key: const Key('words-due-card'),
                              padding: const EdgeInsetsDirectional.all(16),
                              onPressed: canTapDueCard ? _review : null,
                              semanticLabel: canTapDueCard
                                  ? WordsWording.dueCardSemanticLabel(
                                      skillView.dueToday,
                                    )
                                  : null,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Text(
                                    '${skillView.dueToday}',
                                    key: const Key('words-due-count'),
                                    style: NocheType.bigNumber.copyWith(
                                      color: NocheColors.next,
                                    ),
                                  ),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: Text(
                                      dueLabel,
                                      style: NocheType.row.copyWith(
                                        color: NocheColors.text,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsetsDirectional.fromSTEB(
                              16,
                              24,
                              16,
                              0,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                NocheSectionLabel(chartHeading, bottomGap: 16),
                                NocheBarChart(
                                  delay: WordsMotion.chartArrivalDelay,
                                  semanticLabel: chartSemanticLabel,
                                  items: [
                                    NocheBarItem(
                                      label: WordsWording.bucketToday,
                                      value: b.today,
                                      highlighted: true,
                                    ),
                                    NocheBarItem(
                                      label: WordsWording.bucketTomorrow,
                                      value: b.tomorrow,
                                    ),
                                    NocheBarItem(
                                      label: WordsWording.bucketThreeDays,
                                      value: b.threeDays,
                                    ),
                                    NocheBarItem(
                                      label: WordsWording.bucketThisWeek,
                                      value: b.thisWeek,
                                    ),
                                    NocheBarItem(
                                      label: WordsWording.bucketLater,
                                      value: b.later,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          16,
                          24,
                          16,
                          8,
                        ),
                        child: _TabBarSemanticsClip(
                          child: NocheSegmented<WordsSkill>(
                            role: NocheSegmentedRole.tabList,
                            semanticLabel:
                                WordsWording.skillSwitchSemanticLabel,
                            selected: effectiveSkill,
                            onChanged: _selectSkill,
                            options: [
                              const NocheSegmentOption(
                                value: WordsSkill.listening,
                                label: WordsWording.listening,
                              ),
                              const NocheSegmentOption(
                                value: WordsSkill.speaking,
                                label: WordsWording.speaking,
                              ),
                              if (v.tracksReading)
                                const NocheSegmentOption(
                                  value: WordsSkill.reading,
                                  label: WordsWording.reading,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: NocheFollow(
                        contentKey: effectiveSkill,
                        side: _skillFollowSide,
                        distance: WordsMotion.skillListDistance,
                        child: _SkillListViewport(
                          child: _buildSkillList(
                            v,
                            effectiveSkill,
                            skillView,
                            lang,
                            courseLocale,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_notice != null)
                PositionedDirectional(
                  start: 16,
                  end: 16,
                  bottom: 8,
                  child: _NoticeBar(notice: _notice!, locale: courseLocale),
                ),
            ],
          ),
        ),
        // 16 px bottom clearance keeps the CTA comfortably clear above the
        // elevated Pueblo bottom-nav disc (which sits at NocheSize.aboveTabBar).
        Padding(
          padding: const EdgeInsetsDirectional.all(16),
          child: NocheArrive(
            delay: WordsMotion.reviewActionDelay,
            next: _reviewAction(v, effectiveSkill),
            nextSpacing: 8,
            children: [
              if (!v.hasReviewDue)
                Text(
                  v.reviewDoneLineFor(effectiveSkill),
                  key: const Key('words-review-done'),
                  textAlign: TextAlign.center,
                  style: NocheType.row.copyWith(color: NocheColors.label),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSkillList(
    WordsView v,
    WordsSkill skill,
    SkillWordsView skillView,
    Language lang,
    Locale courseLocale,
  ) {
    if (skillView.rows.isEmpty) {
      return Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 16),
        child: Text(switch (skill) {
          WordsSkill.listening => WordsWording.emptyListening,
          WordsSkill.speaking => WordsWording.emptySpeaking,
          WordsSkill.reading => WordsWording.emptyReading,
        }, style: NocheType.body.copyWith(color: NocheColors.label)),
      );
    }
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 4, bottom: 4),
            child: Text(
              WordsWording.stageBarLegend(v.stageMax),
              key: const Key('words-stage-legend'),
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            ),
          ),
          for (var i = 0; i < skillView.rows.length; i++)
            _WordRow(
              entry: skillView.rows[i],
              stageMax: v.stageMax,
              script: lang.script,
              locale: courseLocale,
              showDivider: i < skillView.rows.length - 1,
              onTap: () => unawaited(_openWord(skillView.rows[i].record.w)),
            ),
        ],
      ),
    );
  }
}

/// What the notice says: [word] and the rest of the line.
class _Notice {
  const _Notice(this.id, this.word, this.tail);

  final int id;
  final String word;
  final String tail;

  String get text => '$word$tail';
}

/// The notice over the list: a check disc and a line that says the word is in
/// Repaso, on a text-coloured panel. It does not take touches, and a screen
/// reader reads it out as it appears.
class _NoticeBar extends StatelessWidget {
  const _NoticeBar({required this.notice, required this.locale});

  final _Notice notice;
  final Locale locale;

  @override
  Widget build(BuildContext context) {
    final style = NocheType.body.copyWith(color: NocheColors.ground);
    return IgnorePointer(
      child: Semantics(
        liveRegion: true,
        label: notice.text,
        child: ExcludeSemantics(
          child: NocheArrive(
            key: ValueKey('words-notice:${notice.id}'),
            children: [
              Container(
                key: const Key('words-notice'),
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: NocheColors.text,
                  borderRadius: BorderRadius.circular(NocheSize.tileRadius),
                  boxShadow: const [
                    BoxShadow(color: NocheColors.ground, spreadRadius: 8),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      alignment: AlignmentDirectional.center,
                      decoration: const BoxDecoration(
                        color: addedGood,
                        shape: BoxShape.circle,
                      ),
                      child: const NocheIcon(
                        NocheIcons.check,
                        size: 16,
                        color: NocheColors.onAccent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          style: style,
                          children: [
                            TextSpan(
                              text: notice.word,
                              locale: locale,
                              style: style.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            TextSpan(text: notice.tail),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabBarSemanticsClip extends SingleChildRenderObjectWidget {
  const _TabBarSemanticsClip({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTabBarSemanticsClip();
}

/// Keeps the tab bar and its tab buttons clipped together for semantics so
/// partial scroll-edge clipping never leaves an empty `SemanticsRole.tabBar`.
class _RenderTabBarSemanticsClip extends RenderProxyBox {
  @override
  Rect? describeSemanticsClip(RenderObject? child) => Offset.zero & size;
}

class _SkillListViewport extends StatelessWidget {
  const _SkillListViewport({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: OverflowBox(
        alignment: AlignmentDirectional.topStart,
        minHeight: 0,
        maxHeight: double.infinity,
        fit: OverflowBoxFit.deferToChild,
        child: child,
      ),
    );
  }
}

class _WordsHeader extends StatelessWidget {
  const _WordsHeader({
    required this.languageName,
    required this.title,
    required this.script,
    required this.locale,
    required this.onAddTap,
  });

  final String languageName;
  final String title;
  final String script;
  final Locale locale;
  final VoidCallback? onAddTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    languageName.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NocheType.label.copyWith(color: NocheColors.label),
                  ),
                  const SizedBox(height: 4),
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      locale: locale,
                      style: NocheType.forScript(
                        NocheType.pageTitle,
                        script,
                      ).copyWith(color: NocheColors.text),
                    ),
                  ),
                ],
              ),
            ),
            if (onAddTap != null) ...[
              const SizedBox(width: 8),
              Directionality(
                textDirection: TextDirection.ltr,
                child: NochePill.outline(
                  key: const Key('words-add-pill'),
                  label: WordsWording.addPillLabel,
                  onPressed: onAddTap!,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _WordRow extends StatelessWidget {
  const _WordRow({
    required this.entry,
    required this.stageMax,
    required this.script,
    required this.locale,
    required this.showDivider,
    required this.onTap,
  });

  final WordRowEntry entry;
  final int stageMax;
  final String script;
  final Locale locale;
  final bool showDivider;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final wordStyle = NocheType.forScript(
      NocheType.row,
      script,
    ).copyWith(color: NocheColors.text);
    final dueStyle = NocheType.bodySmall.copyWith(
      fontSize: 12,
      height: 16 / 12,
      color: entry.isDueToday ? NocheColors.next : NocheColors.label,
    );
    final semanticLabel = WordsWording.wordRowSemanticLabel(
      word: entry.record.w,
      dueLine: entry.dueLine,
      stage: entry.stage,
      stageMax: stageMax,
    );

    return Pressable(
      key: ValueKey('word-row:${entry.record.w}'),
      onPressed: onTap,
      semanticLabel: semanticLabel,
      builder: (context, pressed) => Opacity(
        opacity: pressed ? 0.72 : 1,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
          decoration: showDivider
              ? const BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: NocheColors.line, width: 1),
                  ),
                )
              : null,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.record.w,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      locale: locale,
                      style: wordStyle,
                    ),
                    if (entry.dueLine.isNotEmpty)
                      Text(
                        entry.dueLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: dueStyle,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              NocheStageBar(stage: entry.stage, max: stageMax),
            ],
          ),
        ),
      ),
    );
  }
}
