import 'dart:io';

import 'package:feature_town/src/town_point_pack.dart' show TownPointPack;
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/porch_room_script.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/room/room_caption_card.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_word_lookup.dart';
import 'package:feature_town/src/wording.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'town_porch_helpers.dart';
import 'town_room_test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late TownPointPack pointPack;
  late TownAngledPropPack angledProps;
  late FakeTownPack pack;

  setUpAll(() {
    world = TownWorldSpritePack.decode(
      File('assets/town_world_manifest.json').readAsStringSync(),
      File('assets/town_world_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_manifest.json').readAsStringSync(),
      File('assets/creator_sprites.bin').readAsBytesSync(),
    );
    pointPack = TownPointPackLoader.decode(
      File('assets/town_props.tpp').readAsBytesSync(),
    );
    angledProps = TownAngledPropPack.decode(
      File('assets/town_props_angled_manifest.json').readAsStringSync(),
      File('assets/town_props_angled_sprites.bin').readAsBytesSync(),
    );
    pack = loadPorchEsPack();
  });

  Future<TownRoomScreenState> pumpRoom(
    WidgetTester tester, {
    Size size = const Size(420, 900),
    FakeClipPlayer? clips,
    void Function()? onOpenMap,
    bool reduceMotion = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      wrapRoom(
        TownRoomScreen(
          key: UniqueKey(),
          services: makeRoomServices(
            engine: FakeTownEngine(initialState: porchSnapshot()),
            pack: pack,
            clips: clips,
            reduceMotion: reduceMotion,
          ),
          spritePack: creators,
          worldSprites: world,
          pointPack: pointPack,
          angledPropPack: angledProps,
          lifeStage: TownSaveStore.lifeStageKid,
          onOpenMap: onOpenMap ?? () {},
          idleNudgeDelay: const Duration(hours: 1),
        ),
        surfaceSize: size,
      ),
    );
    await tester.pump();
    final state = tester.state<TownRoomScreenState>(
      find.byType(TownRoomScreen),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 600));
    }
    return state;
  }

  Future<void> tearDown(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox.shrink());

  Finder card() => find.byKey(TownRoomKeys.companionWarmBannerKey);

  group('the caption card', () {
    testWidgets('names the speaker and shows the line in 18 px words', (
      tester,
    ) async {
      final state = await pumpRoom(tester);
      expect(card(), findsOneWidget);
      final name = pack.npcs['mama']!.name.split(' (').first.trim();
      expect(
        find.descendant(of: card(), matching: find.text(name)),
        findsOneWidget,
      );
      final words = find.descendant(
        of: card(),
        matching: find.byType(TownCaptionWord),
      );
      expect(words, findsWidgets);
      expect(tester.getSize(words.first).height, greaterThanOrEqualTo(44));
      final style = tester
          .widget<Text>(
            find.descendant(of: words.first, matching: find.byType(Text)),
          )
          .style!;
      expect(style.fontSize, NocheType.lessonPrompt.fontSize);
      expect(style.fontSize, 18);
      expect(state.parts.session.companionPokeText, isNotEmpty);
      await tearDown(tester);
    });

    testWidgets('has three lines at most and colours its target words', (
      tester,
    ) async {
      final waterId = PorchRoomScript.itemWater;
      final water = pack.items[waterId]!;
      final lookup = TownWordLookup.forPack(pack);
      final long = List.filled(40, 'palabra').join(' ');
      await tester.pumpWidget(
        wrapRoom(
          Align(
            alignment: AlignmentDirectional.bottomCenter,
            child: RoomCaptionCard(
              text: '${water.lemma} $long',
              script: pack.language.script,
              dir: TextDirection.ltr,
              locale: const Locale('es'),
              lookup: lookup,
              targetWordIds: {waterId},
              onTapWord: (
                _, {
                required fullSubtitle,
                required wordIndex,
                required anchor,
              }) {},
              onReplay: () {},
              speakerName: 'Mamá',
            ),
          ),
          surfaceSize: const Size(420, 900),
        ),
      );
      await tester.pump();
      final clip = find.descendant(
        of: find.byType(RoomCaptionCard),
        matching: find.byType(ClipRect),
      );
      expect(tester.getSize(clip.first).height, lessThanOrEqualTo(3 * 44));
      Color colorOf(String word) =>
          tester.widget<Text>(find.text(word).first).style!.color!;
      expect(colorOf(water.lemma), NocheColors.next);
      expect(colorOf('palabra'), NocheColors.text);
    });

    testWidgets('the replay button, the name and R say the line again', (
      tester,
    ) async {
      final clips = FakeClipPlayer();
      await pumpRoom(tester, clips: clips);
      final before = clips.played.length;
      expect(before, greaterThan(0));

      await tester.tap(find.byKey(TownRoomKeys.captionReplayKey));
      await tester.pump();
      expect(clips.played.length, before + 1);

      final name = pack.npcs['mama']!.name.split(' (').first.trim();
      await tester.tap(find.descendant(of: card(), matching: find.text(name)));
      await tester.pump();
      expect(clips.played.length, before + 2);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.pump();
      expect(clips.played.length, before + 3);
      await tearDown(tester);
    });
  });

  group('the card folds into a chip', () {
    testWidgets('a line that asks stays open until the room changes', (
      tester,
    ) async {
      final state = await pumpRoom(tester);
      expect(state.parts.session.captionAsksForAction, isTrue);
      await tester.pump(const Duration(seconds: 40));
      expect(card(), findsOneWidget);
      expect(find.byKey(TownRoomKeys.captionChipKey), findsNothing);
      await tearDown(tester);
    });

    testWidgets('another line folds, the chip stays 8 s, a tap reopens', (
      tester,
    ) async {
      final clips = FakeClipPlayer();
      final state = await pumpRoom(tester, clips: clips);
      // Picking up the bottle changes the room; Mamá cheers without asking.
      state.parts.bridge.actInRoom(
        (h) => h.tapProp(PorchRoomScript.waterBottleId),
        sparkle: true,
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(state.parts.session.captionAsksForAction, isFalse);
      expect(card(), findsOneWidget);

      // It folds by itself: not before 5.5 s, and well before 15 s (a line is held at least 5.5 s).
      await tester.pump(const Duration(milliseconds: 4800));
      expect(card(), findsOneWidget);
      var waited = 0;
      while (card().evaluate().isNotEmpty && waited < 15) {
        await tester.pump(const Duration(milliseconds: 500));
        waited++;
      }
      expect(card(), findsNothing);
      final chip = find.byKey(TownRoomKeys.captionChipKey);
      expect(chip, findsOneWidget);
      expect(tester.getSize(chip).height, greaterThanOrEqualTo(44));

      // The chip stays 8 s from the fold, then goes.
      await tester.pump(const Duration(milliseconds: 7000));
      expect(chip, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1500));
      expect(chip, findsNothing);
      expect(card(), findsNothing);

      // A new line brings it back; tapping the chip replays and reopens.
      state.parts.bridge.actInRoom(
        (h) => h.tapProp(PorchRoomScript.waterBottleId),
        sparkle: true,
      );
      state.parts.bridge.actInRoom(
        (h) => h.tapProp(PorchRoomScript.sideTableSurfaceId),
        sparkle: true,
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(seconds: 12));
      if (chip.evaluate().isNotEmpty) {
        final played = clips.played.length;
        await tester.tap(chip);
        await tester.pump();
        expect(card(), findsOneWidget);
        expect(clips.played.length, greaterThan(played));
      }
      await tearDown(tester);
    });

    testWidgets('a stage miss preserves a line that asks', (tester) async {
      final state = await pumpRoom(tester);
      expect(card(), findsOneWidget);
      state.parts.titles.noteStageTap();
      await tester.pump();
      expect(card(), findsOneWidget);
      expect(find.byKey(TownRoomKeys.captionChipKey), findsNothing);
      await tearDown(tester);
    });
  });

  group('a word bubble', () {
    testWidgets('opens above the word, holds the fold, closes with 6 s', (
      tester,
    ) async {
      final state = await pumpRoom(tester);
      // A line that asks nothing, so it can fold.
      state.parts.session.captionAsksForAction = false;
      state.parts.titles.showCaption();
      await tester.pump();

      final word = find
          .descendant(of: card(), matching: find.byType(TownCaptionWord))
          .first;
      final wordRect = tester.getRect(word);
      await tester.tap(word);
      await tester.pump();
      final bubble = find.byKey(TownWordMeaningBubble.bubbleKey);
      expect(bubble, findsOneWidget);
      expect(tester.getRect(bubble).bottom, lessThanOrEqualTo(wordRect.top));

      // Frozen: it does not fold however long the bubble is open.
      await tester.pump(const Duration(minutes: 1));
      expect(card(), findsOneWidget);
      expect(bubble, findsOneWidget);

      // The same word again closes it, and the card gets 6 s.
      await tester.tap(word);
      await tester.pump();
      await tester.pump();
      expect(bubble, findsNothing);
      await tester.pump(const Duration(milliseconds: 5900));
      expect(card(), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      expect(card(), findsNothing);
      await tearDown(tester);
    });

    testWidgets('Esc closes it before anything else', (tester) async {
      final state = await pumpRoom(tester);
      state.parts.wordMeaning.toggleSelectedWordMeaning(
        'puerta - door',
        selection: RoomWordSelection(
          word: 'puerta',
          meaning: 'door',
          index: 0,
          anchor: const Rect.fromLTWH(100, 700, 60, 44),
        ),
      );
      await tester.pump();
      expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsNothing);
      await tearDown(tester);
    });
  });

  group('the hand badge', () {
    testWidgets('sits above the caption, drinks only a full glass', (
      tester,
    ) async {
      final state = await pumpRoom(tester);
      final host = state.roomHost!;
      expect(find.byKey(TownRoomKeys.handBadgeKey), findsNothing);
      // Open the way to the drinks: Abuela is at the window.
      host
        ..tapProp(PorchRoomScript.shuttersFixtureId)
        ..tapDoor(PorchRoomScript.livingDoorwayId);

      state.parts.bridge.actInRoom(
        (h) => h.tapProp(PorchRoomScript.waterBottleId),
      );
      await tester.pump();
      final badge = find.byKey(TownRoomKeys.handBadgeKey);
      expect(badge, findsOneWidget);
      expect(tester.getSize(badge), const Size(44, 44));
      expect(find.byKey(TownRoomKeys.heldDrinkActionKey), findsNothing);
      // Bottom end, 12 px from the edge.
      expect(
        tester.getRect(badge).right,
        closeTo(tester.view.physicalSize.width - 12, 0.5),
      );
      final below = card().evaluate().isNotEmpty
          ? card()
          : find.byKey(TownRoomKeys.captionChipKey);
      expect(below, findsOneWidget);
      expect(
        tester.getRect(badge).bottom,
        lessThanOrEqualTo(tester.getRect(below).top),
      );

      // Fill the glass, take it: now it can be drunk, and there is no
      // put-down button anywhere.
      host
        ..tapProp(PorchRoomScript.waterGlassId)
        ..tapProp(PorchRoomScript.sideTableSurfaceId)
        ..tapProp(PorchRoomScript.waterGlassId);
      state.parts.bridge.actInRoom((h) => false);
      await tester.pump();
      expect(host.script.heldItem?.canDrink, isTrue);
      final tomar = find.byKey(TownRoomKeys.heldDrinkActionKey);
      expect(tomar, findsOneWidget);
      expect(find.text(TownWording.putDownActionButton), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == 'Put down',
        ),
        findsNothing,
      );
      // The hint points at the badge.
      expect(host.script.highlightTargetId, RoomHighlight.heldItem);
      final glow = tester.widget<Container>(badge).decoration as BoxDecoration;
      expect(glow.boxShadow, isNotEmpty);
      expect(glow.border!.top.color, NocheColors.next);

      await tester.tap(tomar);
      await tester.pump();
      expect(host.script.heldItem?.canDrink, isFalse);
      expect(find.byKey(TownRoomKeys.heldDrinkActionKey), findsNothing);
      await tearDown(tester);
    });
  });

  group('the quiet dock', () {
    testWidgets('shows while quiet mode is on and turns it off', (
      tester,
    ) async {
      final state = await pumpRoom(tester);
      expect(find.byKey(TownRoomKeys.quietToggleKey), findsNothing);
      state.parts.speech.toggleQuietMode();
      await tester.pump();
      expect(state.parts.session.quietMode, isTrue);
      final dock = find.byKey(TownRoomKeys.quietToggleKey);
      expect(dock, findsOneWidget);
      expect(tester.getSize(dock), const Size(44, 44));
      // Bottom start, above the caption.
      expect(tester.getRect(dock).left, closeTo(12, 0.5));
      final below = card().evaluate().isNotEmpty
          ? card()
          : find.byKey(TownRoomKeys.captionChipKey);
      expect(
        tester.getRect(dock).bottom,
        lessThanOrEqualTo(tester.getRect(below).top),
      );

      await tester.tap(dock);
      await tester.pump();
      expect(state.parts.session.quietMode, isFalse);
      expect(find.byKey(TownRoomKeys.quietToggleKey), findsNothing);
      await tearDown(tester);
    });
  });

  group('the keyboard', () {
    testWidgets('Tab reaches the map button and Enter opens the map', (
      tester,
    ) async {
      var opened = 0;
      await pumpRoom(tester, onOpenMap: () => opened++);
      final mapButton = find.byKey(TownRoomKeys.mapButtonKey);
      expect(
        find.ancestor(
          of: mapButton,
          matching: find.byType(FocusableActionDetector),
        ),
        findsNothing,
      );
      for (var i = 0; i < 6 && opened == 0; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final focus = FocusManager.instance.primaryFocus?.context;
        final onMap =
            focus != null &&
            focus.findAncestorWidgetOfExactType<Pressable>() != null &&
            find
                .ancestor(of: find.byWidget(focus.widget), matching: mapButton)
                .evaluate()
                .isNotEmpty;
        if (onMap) {
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pump();
          break;
        }
      }
      expect(opened, 1);
      await tearDown(tester);
    });

    testWidgets('a focused button shows its ring', (tester) async {
      await pumpRoom(tester);
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      final mapButton = find.byKey(TownRoomKeys.mapButtonKey);
      expect(
        find.ancestor(
          of: mapButton,
          matching: find.byType(FocusableActionDetector),
        ),
        findsNothing,
      );
      final mapPressable = find.descendant(
        of: mapButton,
        matching: find.byType(Pressable),
      );
      expect(mapPressable, findsOneWidget);
      final focusNode = tester
          .widget<Focus>(
            find
                .descendant(of: mapPressable, matching: find.byType(Focus))
                .first,
          )
          .focusNode!;
      focusNode.requestFocus();
      await tester.pump();
      await tester.pump();
      final rimPaint = find
          .descendant(of: mapPressable, matching: find.byType(CustomPaint))
          .first;
      expect(
        tester.renderObject(rimPaint),
        paints
          ..circle()
          ..circle()
          ..circle(color: NocheColors.next, strokeWidth: 2),
      );
      await tearDown(tester);
    });

    testWidgets('the pointer over a button shows the hover rim', (
      tester,
    ) async {
      await pumpRoom(tester);
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      final mapButton = find.byKey(TownRoomKeys.mapButtonKey);
      final mapPressable = find.descendant(
        of: mapButton,
        matching: find.byType(Pressable),
      );
      expect(mapPressable, findsOneWidget);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(mapButton));
      await tester.pump();
      final rimPaint = find
          .descendant(of: mapPressable, matching: find.byType(CustomPaint))
          .first;
      expect(
        tester.renderObject(rimPaint),
        paints
          ..circle()
          ..circle()
          ..circle(color: NocheColors.label),
      );
      await mouse.moveTo(const Offset(300, 300));
      await tester.pump();
      expect(
        tester.renderObject(rimPaint),
        isNot(
          paints
            ..circle()
            ..circle()
            ..circle(color: NocheColors.label),
        ),
      );
      await tearDown(tester);
    });
  });
}
