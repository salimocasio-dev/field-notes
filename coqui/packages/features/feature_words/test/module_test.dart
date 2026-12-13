// The module and the dev entry.
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_words/feature_words.dart';
import 'package:feature_words/src/add_box.dart';
import 'package:feature_words/src/wording.dart';
import 'package:feature_words/src/words_tab.dart';
import 'package:feature_words/src/words_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/dev_main.dart';
import '../tool/dev_services.dart';
import 'support.dart';

void main() {
  test(
    'the module is words, and its tab uses the course language tab name',
    () {
      final s = fakeServices();
      const m = WordsModule();
      expect(m.id, 'words');
      final tab = m.tab(s)!;
      expect(tab.id, 'words');
      expect(tab.label, Language.spanish.tabNames['words']);
      expect(
        m.imageUrl('word_assets/casa.png'),
        'libros/word_assets/casa.png?v=39',
      );
      expect(
        m.imageProvider('libros/word_assets/casa.png?v=39'),
        isA<NetworkImage>(),
      );
    },
  );

  test('WordsModule forwards custom imageUrl and imageProvider to tab and screenFor', () {
    String customUrl(String path) => 'https://cdn.example/$path';
    final customProvider = fakeWordImageProvider();
    final m = WordsModule(imageUrl: customUrl, imageProvider: customProvider);
    final s = fakeServices();

    final tabWidget = m.tab(s)!.builder(_FakeBuildContext()) as WordsTab;
    expect(tabWidget.imageUrl, same(customUrl));
    expect(tabWidget.imageProvider, same(customProvider));

    final routeTab = m.screenFor(const TabRoute('words'), s) as WordsTab;
    expect(routeTab.imageUrl, same(customUrl));
    expect(routeTab.imageProvider, same(customProvider));

    final addSheet = m.screenFor(const AddWordRoute(), s) as AddWordSheet;
    expect(addSheet.imageUrl, same(customUrl));
    expect(addSheet.imageProvider, same(customProvider));
  });

  testWidgets('screenFor answers its own tab, AddWordRoute, and nothing else', (
    tester,
  ) async {
    final s = fakeServices();
    const m = WordsModule();
    expect(m.screenFor(const TabRoute('words'), s), isNotNull);
    expect(m.screenFor(const AddWordRoute(), s), isA<AddWordSheet>());
    for (final r in <AppRoute>[
      const TabRoute('map'),
      const TabRoute('library'),
      const TabRoute('speak'),
      const TabRoute('me'),
      const StoryRoute('la-lluvia'),
      const StoryRoute('la-lluvia', listen: true),
      const ReviewRoute(),
      const ReviewRoute(practice: true),
      const LevelCheckRoute(),
      const BookRoute('la-lluvia'),
      const CallRoute('casa'),
      const VoiceTestRoute(),
    ]) {
      expect(m.screenFor(r, s), isNull, reason: '$r');
    }
  });

  test(
    'screenFor returns null for AddWordRoute when supportsAddedWords is false',
    () {
      final s = fakeServices(progress: _PlainProgressStore());
      const m = WordsModule();
      expect(m.screenFor(const TabRoute('words'), s), isNotNull);
      expect(m.screenFor(const AddWordRoute(), s), isNull);
    },
  );

  testWidgets('the tab renders Words rows from sample stories', (tester) async {
    final rig = Rig();
    await rig.playSampleStories();
    await pumpTab(tester, rig);
    expect(find.text(WordsWording.screenTitle), findsOneWidget);
    expect(find.byType(NocheStageBar), findsWidgets);
  });

  group('the dev entry', () {
    for (final state in devStates) {
      testWidgets('opens on the fakes in the state "$state"', (tester) async {
        tester.view.physicalSize = const Size(412 * 2.625, 915 * 2.625);
        tester.view.devicePixelRatio = 2.625;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(devApp(state: state));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(WordsTab),
            matching: find.text(WordsWording.screenTitle),
          ),
          findsOneWidget,
        );
        expect(find.byType(NocheTabBar), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'the word sheet opens via showNocheSheet over the tab bar scrim',
      (tester) async {
        tester.view.physicalSize = const Size(412 * 2.625, 915 * 2.625);
        tester.view.devicePixelRatio = 2.625;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(devApp(state: 'curso'));
        await tester.pumpAndSettle();
        expect(find.byType(NocheTabBar), findsOneWidget);
        final firstWord = rowOrder(tester).first;
        await tapWordRow(tester, firstWord);
        expect(sheet, findsOneWidget);
        expect(
          tester.getRect(find.byType(AnimatedModalBarrier).last),
          const Rect.fromLTWH(0, 0, 412, 915),
        );
        // Tapping the scrim near the top closes the sheet.
        await tester.tapAt(const Offset(206, 40));
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
      },
    );

    testWidgets('mid-course: shows SPANISH Words, due card, and Start review', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412 * 2.625, 915 * 2.625);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(devApp(state: 'curso'));
      await tester.pumpAndSettle();
      expect(
        find.text(Language.spanish.englishName.toUpperCase()),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(WordsTab),
          matching: find.text(WordsWording.screenTitle),
        ),
        findsOneWidget,
      );
      expect(find.text(WordsWording.startReview), findsOneWidget);
      expect(find.byType(NocheBarChart), findsOneWidget);
      expect(find.byType(NocheSegmented<WordsSkill>), findsOneWidget);
    });
  });
}

/// Minimal [ProgressStore] stub without [AddedWordsProgressStore].
class _PlainProgressStore implements ProgressStore {
  @override
  Stream<void> get changes => const Stream.empty();

  @override
  List<WordRecord> get words => const [];

  @override
  Map<String, dynamic>? get levelResult => null;

  @override
  List<String> due(Skill skill, {int? at}) => const [];

  @override
  bool played(String id) => false;

  @override
  bool openForSpeaking(String word) => false;

  @override
  List<String> get added => const [];

  @override
  void add(String wordOrGoal) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBuildContext implements BuildContext {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
