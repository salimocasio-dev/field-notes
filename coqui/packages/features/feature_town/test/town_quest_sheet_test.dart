import 'dart:typed_data';

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/quests/town_quest_sheet.dart';
import 'package:feature_town/src/quests/town_room_play_controller.dart';
import 'package:feature_town/src/quests/town_room_quest.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Sprite _makeSprite() =>
    Sprite(18, 18, Uint32List(18 * 18)..fillRange(0, 18 * 18, 0xFFFFFFFF));

Widget _wrapSheet(
  Widget child, {
  TextDirection dir = TextDirection.ltr,
  Size size = const Size(360, 640),
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(size: size),
    child: Directionality(
      textDirection: dir,
      child: Scaffold(
        body: Align(alignment: AlignmentDirectional.bottomCenter, child: child),
      ),
    ),
  ),
);

bool _isRedColor(Color color) {
  final r = color.r;
  final g = color.g;
  final b = color.b;
  // Detect red/crimson danger hues (high red, low green and blue).
  return color.a > 0 && r > 0.55 && g < 0.30 && b < 0.30;
}

void _assertZeroRedInTree(WidgetTester tester) {
  for (final element in find.byType(Container).evaluate()) {
    final w = element.widget as Container;
    final dec = w.decoration;
    if (dec is BoxDecoration) {
      if (dec.color != null) {
        expect(
          _isRedColor(dec.color!),
          isFalse,
          reason: 'Unexpected red fill ${dec.color}',
        );
      }
      final border = dec.border;
      if (border is Border) {
        for (final side in [
          border.top,
          border.right,
          border.bottom,
          border.left,
        ]) {
          expect(
            _isRedColor(side.color),
            isFalse,
            reason: 'Unexpected red border ${side.color}',
          );
        }
      }
    }
  }
  for (final element in find.byType(Text).evaluate()) {
    final w = element.widget as Text;
    final c = w.style?.color;
    if (c != null) {
      expect(_isRedColor(c), isFalse, reason: 'Unexpected red text $c');
    }
  }
  for (final element in find.byType(NocheIcon).evaluate()) {
    final w = element.widget as NocheIcon;
    expect(
      _isRedColor(w.color),
      isFalse,
      reason: 'Unexpected red icon ${w.color}',
    );
  }
}

void main() {
  group('TownQuestButton & TownQuestSheet', () {
    test(
      'fromController respects reveal gating and clamps iconItemIds to 2',
      () {
        final pack = FakeTownPack(
          signs: const {
            'q1_key': 'Riega la planta.',
            'q2_key': 'Cierra la ventana. ¡Adiós, Abuela!',
          },
        );
        final script = TownRoomPlayScript(
          roomId: 'room_1',
          things: const [
            TownRoomThingSpec(
              id: 'bottle',
              itemId: 'item_bottle',
              initialSurfaceId: 'table',
            ),
          ],
          surfaces: const [
            TownRoomSurfaceSpec(id: 'table', itemId: 'item_table'),
          ],
          quests: [
            TownRoomQuest(
              id: 'q1',
              labelKey: 'q1_key',
              iconItemIds: const ['item_bottle', 'item_plant', 'item_extra'],
              doneWhen: const TownStateCondition.thingHeld('bottle'),
            ),
            TownRoomQuest(
              id: 'q2',
              labelKey: 'q2_key',
              iconItemIds: const ['item_window', 'item_abuela'],
              revealWhen: const TownStateCondition.questDone('q1'),
              doneWhen: const TownStateCondition.flag('never'),
            ),
          ],
        );

        final ctrl = TownRoomPlayController(
          script: script,
          pack: pack,
          lineDeck: TownA1LineDeck(rng: FakeRng(1)),
        );
        ctrl.enterRoom();

        var items = TownQuestCardItem.fromController(ctrl, pack);
        expect(items.length, 1);
        expect(items.first.id, 'q1');
        expect(items.first.iconItemIds, ['item_bottle', 'item_plant']);
        expect(items.first.isDone, isFalse);

        ctrl.takeThing('bottle');
        items = TownQuestCardItem.fromController(ctrl, pack);
        expect(items.length, 2);
        expect(items[0].isDone, isTrue);
        expect(items[1].id, 'q2');
        expect(items[1].isDone, isFalse);
      },
    );

    testWidgets(
      'renders active/done states, max 2 PixelViews, word tap, meaning chip, and zero red',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final tapped = <({String word, String? full, int? index})>[];
        var closed = false;
        var buttonTapped = false;
        final sprite = _makeSprite();

        final items = [
          TownQuestCardItem(
            id: 'done_q',
            sentence: 'Riega la planta.',
            iconItemIds: const ['item_bottle', 'item_plant', 'item_extra'],
            isDone: true,
          ),
          TownQuestCardItem(
            id: 'active_q',
            sentence: 'Cierra la ventana. ¡Adiós, Abuela!',
            iconItemIds: const ['item_window', 'item_abuela'],
            isDone: false,
          ),
        ];

        await tester.pumpWidget(
          _wrapSheet(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TownQuestButton(
                  hasActiveQuests: true,
                  onPressed: () => buttonTapped = true,
                ),
                const SizedBox(height: 8),
                TownQuestSheet(
                  items: items,
                  script: 'Latn',
                  dir: TextDirection.ltr,
                  locale: const Locale('es'),
                  selectedWordMeaning: 'ventana — window',
                  resolveItemSprite: (_) => sprite,
                  onClose: () => closed = true,
                  onTapWord: (w, {fullSubtitle, wordIndex}) {
                    tapped.add((word: w, full: fullSubtitle, index: wordIndex));
                  },
                ),
              ],
            ),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        _assertZeroRedInTree(tester);

        // Quest button works.
        await tester.tap(find.byKey(TownQuestKeys.questButtonKey));
        await tester.pump();
        expect(buttonTapped, isTrue);

        // Sheet and word meaning chip visible.
        expect(find.byKey(TownQuestKeys.questSheetKey), findsOneWidget);
        expect(find.byKey(TownQuestKeys.questWordMeaningKey), findsOneWidget);
        expect(find.text('ventana — window'), findsOneWidget);

        // Done card has check & strike; active card does not.
        expect(
          find.byKey(TownQuestKeys.questCheckKey('done_q')),
          findsOneWidget,
        );
        expect(
          find.byKey(TownQuestKeys.questStrikeKey('done_q')),
          findsOneWidget,
        );
        expect(
          find.byKey(TownQuestKeys.questCheckKey('active_q')),
          findsNothing,
        );
        expect(
          find.byKey(TownQuestKeys.questStrikeKey('active_q')),
          findsNothing,
        );

        final doneWord = tester.widget<Text>(find.text('planta.'));
        expect(doneWord.style?.decoration, TextDecoration.lineThrough);
        final activeWord = tester.widget<Text>(find.text('ventana.'));
        expect(activeWord.style?.decoration, TextDecoration.none);

        // Max 2 prop thumbnails rendered per card (3rd icon clamped out).
        expect(
          find.byKey(TownQuestKeys.questIconKey('done_q', 'item_bottle')),
          findsOneWidget,
        );
        expect(
          find.byKey(TownQuestKeys.questIconKey('done_q', 'item_plant')),
          findsOneWidget,
        );
        expect(
          find.byKey(TownQuestKeys.questIconKey('done_q', 'item_extra')),
          findsNothing,
        );
        expect(find.byType(PixelView), findsNWidgets(4));

        // 360px width: active long caption fits cleanly in <= 2 rows.
        final wrapBox = tester.renderObject<RenderBox>(
          find.descendant(
            of: find.byKey(TownQuestKeys.questCardKey('active_q')),
            matching: find.byType(Wrap),
          ),
        );
        expect(wrapBox.size.height, lessThanOrEqualTo(36.0));

        // Tap a word and verify callback receives stripped token.
        await tester.tap(find.text('ventana.'));
        await tester.pump();
        expect(tapped.length, 1);
        expect(tapped.first.word, 'ventana');
        expect(tapped.first.full, 'Cierra la ventana. ¡Adiós, Abuela!');
        expect(tapped.first.index, 2);

        // Per-word button semantics without duplicate card-level sentence label.
        expect(find.bySemanticsLabel('ventana.'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Cierra la ventana. ¡Adiós, Abuela!'),
          findsNothing,
        );

        // Close button fires onClose.
        await tester.tap(find.byKey(TownQuestKeys.questCloseButtonKey));
        await tester.pump();
        expect(closed, isTrue);
      },
    );

    testWidgets('renders cleanly in RTL and via showTownQuestSheet', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Direct RTL render with empty list.
      await tester.pumpWidget(
        _wrapSheet(
          TownQuestSheet(
            items: const [],
            script: 'Arab',
            dir: TextDirection.rtl,
            locale: const Locale('ar'),
            onTapWord: (_, {fullSubtitle, wordIndex}) {},
          ),
          dir: TextDirection.rtl,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      _assertZeroRedInTree(tester);

      // Direct RTL render with cards.
      await tester.pumpWidget(
        _wrapSheet(
          TownQuestSheet(
            items: [
              TownQuestCardItem(
                id: 'rtl_q',
                sentence: 'افتح الباب الآن',
                iconItemIds: const ['item_door'],
                isDone: false,
              ),
            ],
            script: 'Arab',
            dir: TextDirection.rtl,
            locale: const Locale('ar'),
            onTapWord: (_, {fullSubtitle, wordIndex}) {},
          ),
          dir: TextDirection.rtl,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      _assertZeroRedInTree(tester);

      // Modal showTownQuestSheet open & close.
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TownQuestButton(
                  onPressed: () {
                    showTownQuestSheet(
                      context,
                      items: [
                        TownQuestCardItem(
                          id: 'modal_q',
                          sentence: 'Riega la planta.',
                          isDone: false,
                        ),
                      ],
                      script: 'Latn',
                      dir: TextDirection.ltr,
                      locale: const Locale('es'),
                      onTapWord: (_, {fullSubtitle, wordIndex}) {},
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(TownQuestKeys.questButtonKey));
      await tester.pumpAndSettle();
      expect(find.byKey(TownQuestKeys.questSheetKey), findsOneWidget);

      await tester.tap(find.byKey(TownQuestKeys.questCloseButtonKey));
      await tester.pumpAndSettle();
      expect(find.byKey(TownQuestKeys.questSheetKey), findsNothing);
    });

    test('fromController skips quests whose labelKey is missing or empty', () {
      final pack = FakeTownPack(
        signs: const {'q1_key': 'Riega la planta.', 'q3_empty': '   '},
      );
      final script = TownRoomPlayScript(
        roomId: 'room_1',
        quests: [
          TownRoomQuest(
            id: 'q1',
            labelKey: 'q1_key',
            doneWhen: const TownStateCondition.flag('never'),
          ),
          TownRoomQuest(
            id: 'q2_missing',
            labelKey: 'missing_sign_key',
            doneWhen: const TownStateCondition.flag('never'),
          ),
          TownRoomQuest(
            id: 'q3_blank',
            labelKey: 'q3_empty',
            doneWhen: const TownStateCondition.flag('never'),
          ),
        ],
      );

      final ctrl = TownRoomPlayController(
        script: script,
        pack: pack,
        lineDeck: TownA1LineDeck(rng: FakeRng(1)),
      );
      ctrl.enterRoom();

      final items = TownQuestCardItem.fromController(ctrl, pack);
      expect(items.map((e) => e.id).toList(), ['q1']);
      expect(items.single.sentence, 'Riega la planta.');
    });

    testWidgets(
      'showTownQuestSheet updates meaning chip reactively via ValueNotifier',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final meaningNotifier = ValueNotifier<String?>(null);
        final itemsNotifier = ValueNotifier<bool>(false);
        addTearDown(meaningNotifier.dispose);
        addTearDown(itemsNotifier.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TownQuestButton(
                    onPressed: () {
                      showTownQuestSheet(
                        context,
                        items: const [],
                        itemsListenable: itemsNotifier,
                        itemsBuilder: () => [
                          TownQuestCardItem(
                            id: 'modal_q',
                            sentence: 'Riega la planta.',
                            isDone: itemsNotifier.value,
                          ),
                        ],
                        script: 'Latn',
                        dir: TextDirection.ltr,
                        locale: const Locale('es'),
                        selectedWordMeaningListenable: meaningNotifier,
                        onTapWord: (word, {fullSubtitle, wordIndex}) {
                          if (word == 'planta') {
                            meaningNotifier.value = 'planta — plant';
                            itemsNotifier.value = true;
                          }
                        },
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        await tester.tap(find.byKey(TownQuestKeys.questButtonKey));
        await tester.pumpAndSettle();
        expect(find.byKey(TownQuestKeys.questWordMeaningKey), findsNothing);
        expect(
          find.byKey(TownQuestKeys.questCheckKey('modal_q')),
          findsNothing,
        );

        await tester.tap(find.text('planta.'));
        await tester.pump();

        expect(find.byKey(TownQuestKeys.questWordMeaningKey), findsOneWidget);
        expect(find.text('planta — plant'), findsOneWidget);
        expect(
          find.byKey(TownQuestKeys.questCheckKey('modal_q')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(TownQuestKeys.questCloseButtonKey));
        await tester.pumpAndSettle();
      },
    );
  });
}
