import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show SemanticsAction, SemanticsHitTestBehavior;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_caption_card.dart';
import 'package:feature_town/src/room/room_choice_dock.dart';
import 'package:feature_town/src/room/room_goal_ring.dart';
import 'package:feature_town/src/room/room_hand_badge.dart';
import 'package:feature_town/src/room/room_stage_view.dart';
import 'package:feature_town/src/room/town_3d_room_canvas_view.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_word_lookup.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'town_porch_helpers.dart';
import 'town_room_test_helpers.dart';

Widget _focusHarness(Widget child, {FocusNode? sentinelFocus}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(
          navigationMode: NavigationMode.traditional,
          size: Size(412, 915),
          devicePixelRatio: 1,
          disableAnimations: true,
        ),
        child: Shortcuts(
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.tab): NextFocusIntent(),
          },
          child: Actions(
            actions: {NextFocusIntent: NextFocusAction()},
            child: FocusScope(
              autofocus: true,
              child: FocusTraversalGroup(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    child,
                    if (sentinelFocus != null)
                      Focus(
                        focusNode: sentinelFocus,
                        child: const SizedBox(width: 10, height: 10),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late TownPointPack pointPack;
  late TownAngledPropPack angledProps;
  late FakeTownPack esPack;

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
    esPack = loadPorchEsPack();
  });

  group('HUD controls use Pressable single Tab stop & activation', () {
    Future<void> expectSingleStopAndActivation(
      WidgetTester tester, {
      required Finder target,
      required int Function() count,
      required Widget widget,
    }) async {
      final sentinel = FocusNode(debugLabel: 'sentinel');
      addTearDown(sentinel.dispose);
      await tester.pumpWidget(_focusHarness(widget, sentinelFocus: sentinel));
      await tester.pump();

      expect(find.byType(FocusableActionDetector), findsNothing);
      final pressable = find.descendant(
        of: target,
        matching: find.byType(Pressable),
      );
      expect(
        pressable.evaluate().isNotEmpty ||
            find
                .ancestor(of: target, matching: find.byType(Pressable))
                .evaluate()
                .isNotEmpty ||
            tester.widget(target) is Pressable,
        isTrue,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final primary = FocusManager.instance.primaryFocus;
      expect(primary, isNotNull);
      expect(
        primary!.context!.findAncestorWidgetOfExactType<Pressable>(),
        isNotNull,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(count(), 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(count(), 2);

      // Next Tab moves directly past the control to the sentinel (single Tab stop).
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(sentinel.hasPrimaryFocus, isTrue);
    }

    testWidgets('TownRoomRoundButton map, replay, and chip', (tester) async {
      var mapCount = 0;
      await expectSingleStopAndActivation(
        tester,
        target: find.byKey(TownRoomKeys.mapButtonKey),
        count: () => mapCount,
        widget: TownRoomRoundButton(
          key: TownRoomKeys.mapButtonKey,
          icon: NocheIcons.map,
          semanticLabel: 'Map',
          onPressed: () => mapCount++,
        ),
      );

      var replayCount = 0;
      await expectSingleStopAndActivation(
        tester,
        target: find.byKey(TownRoomKeys.captionReplayKey),
        count: () => replayCount,
        widget: SizedBox(
          width: 360,
          child: RoomCaptionCard(
            text: 'agua',
            script: 'Latn',
            dir: TextDirection.ltr,
            locale: const Locale('es'),
            lookup: TownWordLookup.forPack(esPack),
            targetWordIds: const <String>{},
            locked: true,
            onTapWord: (
              _, {
              required fullSubtitle,
              required wordIndex,
              required anchor,
            }) {},
            onReplay: () => replayCount++,
          ),
        ),
      );

      var chipCount = 0;
      await expectSingleStopAndActivation(
        tester,
        target: find.byKey(TownRoomKeys.captionChipKey),
        count: () => chipCount,
        widget: RoomCaptionChip(onTap: () => chipCount++),
      );
    });

    testWidgets('TownGoalRingButton via RoomGoalRing.button', (tester) async {
      var ringCount = 0;
      final button = RoomGoalRing.button(
        card: const QuestCard(
          id: 'q1',
          labelKey: 'quest_card_water',
          isDone: false,
          stepsDone: 1,
          stepsTotal: 3,
          iconOnly: true,
        ),
        justDone: null,
        pack: esPack,
        icons: null,
        onPressed: () => ringCount++,
      )!;
      await expectSingleStopAndActivation(
        tester,
        target: find.byKey(TownRoomKeys.goalRingKey),
        count: () => ringCount,
        widget: button,
      );
    });

    testWidgets('RoomHandBadge disc and consume button', (tester) async {
      var consumeCount = 0;
      var discCount = 0;
      final sentinel = FocusNode(debugLabel: 'hand_sentinel');
      addTearDown(sentinel.dispose);
      await tester.pumpWidget(
        _focusHarness(
          RoomHandBadge(
            held: const HeldItemView(
              id: 'held_water_1',
              itemId: 'item_water',
              canDrink: true,
            ),
            pack: esPack,
            sprite: null,
            glowing: false,
            onDrink: () => consumeCount++,
            onTapBadge: () => discCount++,
            reduceMotion: true,
          ),
          sentinelFocus: sentinel,
        ),
      );
      await tester.pump();
      expect(find.byType(FocusableActionDetector), findsNothing);

      // Stop 1: consume action button.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<Pressable>()!
            .key,
        TownRoomKeys.heldDrinkActionKey,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(consumeCount, 2);
      expect(discCount, 0);

      // Stop 2: held-item disc.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        find.descendant(
          of: find.byWidget(
            FocusManager.instance.primaryFocus!.context!
                .findAncestorWidgetOfExactType<Pressable>()!,
          ),
          matching: find.byKey(TownRoomKeys.handBadgeKey),
        ),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(discCount, 2);
      expect(consumeCount, 2);

      // Next Tab exits to sentinel.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(sentinel.hasPrimaryFocus, isTrue);
    });

    testWidgets('RoomQuietDock', (tester) async {
      var quietCount = 0;
      await expectSingleStopAndActivation(
        tester,
        target: find.byKey(TownRoomKeys.quietToggleKey),
        count: () => quietCount,
        widget: RoomQuietDock(onToggle: () => quietCount++),
      );
    });

    testWidgets('RoomChoiceDock nod and decline buttons', (tester) async {
      final picked = <String>[];
      await expectSingleStopAndActivation(
        tester,
        target: find.byKey(TownRoomKeys.choiceDockNodKey),
        count: () => picked.where((c) => c == 'yes').length,
        widget: RoomChoiceDock.nodButton(onPickChoice: picked.add),
      );

      picked.clear();
      await expectSingleStopAndActivation(
        tester,
        target: find.byKey(TownRoomKeys.choiceDockDeclineKey),
        count: () => picked.where((c) => c == 'no').length,
        widget: RoomChoiceDock.declineButton(onPickChoice: picked.add),
      );
    });
  });

  group('RoomCaptionCard uses TownCaptionWord for syllable highlighting', () {
    testWidgets(
      'steps active syllable in NocheColors.next, separator in NocheColors.label, then lights all',
      (tester) async {
        final lookup = TownWordLookup.forPack(esPack);
        await tester.pumpWidget(
          wrapRoom(
            Align(
              alignment: AlignmentDirectional.bottomCenter,
              child: RoomCaptionCard(
                text: 'Ma—mi',
                script: 'Latn',
                dir: TextDirection.ltr,
                locale: const Locale('es'),
                lookup: lookup,
                targetWordIds: const <String>{},
                highlightSyllables: true,
                reduceMotion: false,
                onTapWord: (
                  _, {
                  required fullSubtitle,
                  required wordIndex,
                  required anchor,
                }) {},
                onReplay: () {},
              ),
            ),
          ),
        );
        await tester.pump();

        final wordFinder = find.byType(TownCaptionWord);
        expect(wordFinder, findsOneWidget);

        Text richWord() => tester.widget<Text>(
          find.descendant(of: wordFinder, matching: find.byType(Text)),
        );

        List<InlineSpan> spans() =>
            (richWord().textSpan! as TextSpan).children!;

        // Step 0: syllable 0 lit, separator label, syllable 1 base text.
        expect(richWord().style!.color, NocheColors.text);
        expect((spans()[0] as TextSpan).text, 'Ma');
        expect((spans()[0] as TextSpan).style!.color, NocheColors.next);
        expect((spans()[1] as TextSpan).text, ' — ');
        expect((spans()[1] as TextSpan).style!.color, NocheColors.label);
        expect((spans()[2] as TextSpan).text, 'mi');
        expect((spans()[2] as TextSpan).style, isNull);

        // Step 1: syllable 1 lit, syllable 0 base text.
        await tester.pump(TownMotion.syllableHighlightStep);
        expect((spans()[0] as TextSpan).style, isNull);
        expect((spans()[1] as TextSpan).style!.color, NocheColors.label);
        expect((spans()[2] as TextSpan).style!.color, NocheColors.next);

        // Final step (-2): all syllables lit.
        await tester.pump(TownMotion.syllableHighlightStep);
        expect((spans()[0] as TextSpan).style!.color, NocheColors.next);
        expect((spans()[1] as TextSpan).style!.color, NocheColors.label);
        expect((spans()[2] as TextSpan).style!.color, NocheColors.next);
      },
    );

    testWidgets(
      'the same model restarts with playback and scales to the clip',
      (tester) async {
        final lookup = TownWordLookup.forPack(esPack);
        Widget model(int generation) => wrapRoom(
          RoomCaptionCard(
            text: 'Te—st',
            script: 'Latn',
            dir: TextDirection.ltr,
            locale: const Locale('en'),
            lookup: lookup,
            targetWordIds: const {},
            highlightSyllables: true,
            clipDuration: const Duration(seconds: 2),
            playGeneration: generation,
            onTapWord: (
              _, {
              required fullSubtitle,
              required wordIndex,
              required anchor,
            }) {},
            onReplay: () {},
          ),
        );
        Color? firstColor() {
          final word = tester.widget<Text>(
            find.descendant(
              of: find.byType(TownCaptionWord),
              matching: find.byType(Text),
            ),
          );
          return ((word.textSpan! as TextSpan).children!.first as TextSpan)
              .style
              ?.color;
        }

        await tester.pumpWidget(model(1));
        await tester.pump(const Duration(milliseconds: 900));
        expect(firstColor(), NocheColors.next);
        await tester.pump(const Duration(milliseconds: 100));
        expect(firstColor(), isNull);
        await tester.pumpWidget(model(2));
        expect(firstColor(), NocheColors.next);
      },
    );

    testWidgets('reduceMotion lights all syllables immediately', (
      tester,
    ) async {
      final lookup = TownWordLookup.forPack(esPack);
      await tester.pumpWidget(
        wrapRoom(
          Align(
            alignment: AlignmentDirectional.bottomCenter,
            child: RoomCaptionCard(
              text: 'Ma—mi',
              script: 'Latn',
              dir: TextDirection.ltr,
              locale: const Locale('es'),
              lookup: lookup,
              targetWordIds: const <String>{},
              highlightSyllables: true,
              reduceMotion: true,
              onTapWord: (
                _, {
                required fullSubtitle,
                required wordIndex,
                required anchor,
              }) {},
              onReplay: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      final richWord = tester.widget<Text>(
        find.descendant(
          of: find.byType(TownCaptionWord),
          matching: find.byType(Text),
        ),
      );
      final spans = (richWord.textSpan! as TextSpan).children!;
      expect((spans[0] as TextSpan).style!.color, NocheColors.next);
      expect((spans[1] as TextSpan).style!.color, NocheColors.label);
      expect((spans[2] as TextSpan).style!.color, NocheColors.next);
    });
  });

  group('RoomStageView non-blocking GPU Canvas semantics', () {
    testWidgets(
      'exposes statusSemantic directly via Town3dRoomCanvasView without ExcludeSemantics or PixelView and preserves onTapPixel',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          final layout = esPack.rooms['family_house_front']!;
          final bundle = TownRoomVisualBundle.build(
            layout: layout,
            pack: esPack,
            isHomeBuilding: true,
            worldSprites: world,
            pointPack: pointPack,
            angledPropPack: angledProps,
          );
          final snapshot = porchSnapshot(roomId: 'family_house_front');
          const frame = StoryFrame(240, 180, 1);
          bundle.renderFrame(
            frame: frame,
            cam: const [0, 0, 1260, 1080],
            snapshot: snapshot,
            pack: esPack,
            isHomeBuilding: true,
            activeFlags: const {},
            activeHomeItemToggles: const {},
            playerX: layout.spots['spawn']!.x,
            playerY: layout.spots['spawn']!.y,
            playerDirection: CreatorDirection.front,
            playerPose: CreatorPose.idle,
            animTick: 0,
            spritePack: creators,
          );
          final pixels = Uint32List(0);
          final repaint = ChangeNotifier();
          addTearDown(repaint.dispose);
          final recordedTaps = <(int, int)>[];

          await tester.pumpWidget(
            wrapRoom(
              SizedBox(
                width: 360,
                height: 270,
                child: RoomStageView(
                  scene: RoomStageScene(
                    snapshot: snapshot,
                    pack: esPack,
                    bundle: bundle,
                    locale: const Locale('es'),
                    isListeningPrompt: false,
                    topNeed: null,
                  ),
                  geometry: const RoomStageGeometry(
                    availW: 360,
                    availH: 270,
                    displayW: 360,
                    displayH: 270,
                    padTop: 0,
                    bottomOverlayClearY: 0,
                    topHudClearPicY: 0,
                  ),
                  picture: RoomStagePicture(
                    pixels: pixels,
                    frame: frame,
                    cam: const [0, 0, 1260, 1080],
                    repaint: repaint,
                    cornerFadeOpacity: 1.0,
                    reduceMotion: true,
                    frame3d: () => bundle.last3dFrame,
                  ),
                  live: RoomStageLive(
                    frame: () => frame,
                    cam: () => const [0, 0, 1260, 1080],
                    corner: () => TownRoomCorner.se,
                    panX: (_) => 0.0,
                    topHudHeight: () => 48.0,
                    npcHitRects: () => const <String, TownPicRect>{},
                    npcDrawn: (_) => null,
                    hiddenDoorwayIds: () => const <String>{},
                    guidedDoorwayId: () => null,
                  ),
                  taps: RoomStageTaps(
                    onTapPixel: (dx, dy) => recordedTaps.add((dx, dy)),
                    onNpcTapDown: (_) {},
                    takeNpcTapDown: () => null,
                    onRoomTap: (_) {},
                  ),
                  canOpenMap: true,
                  sleepTransitionActive: false,
                ),
              ),
            ),
          );
          await tester.pump();

          final canvasView = find.byType(Town3dRoomCanvasView);
          expect(canvasView, findsOneWidget);
          expect(find.byType(PixelView), findsNothing);
          expect(
            find.ancestor(
              of: canvasView,
              matching: find.byType(ExcludeSemantics),
            ),
            findsNothing,
          );

          final canvasSemantics = tester.widget<Semantics>(
            find
                .descendant(of: canvasView, matching: find.byType(Semantics))
                .first,
          );
          expect(canvasSemantics.properties.image, isTrue);
          expect(
            canvasSemantics.properties.hitTestBehavior,
            SemanticsHitTestBehavior.transparent,
          );
          expect(canvasSemantics.properties.onTap, isNull);
          expect(canvasSemantics.properties.label, isNotEmpty);

          final node = tester.getSemantics(canvasView);
          final data = node.getSemanticsData();
          expect(data.flagsCollection.isImage, isTrue);
          expect(data.hasAction(SemanticsAction.tap), isFalse);

          await tester.tap(find.byKey(TownRoomKeys.stagePixelViewKey));
          await tester.pump();
          expect(recordedTaps, isNotEmpty);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );
  });

  group('Keyed 3D bedroom touch area (#1271)', () {
    testWidgets(
      'family_house_bedroom at 412x915 default zoom exposes hit-testable clothes target and opens closet',
      (tester) async {
        const size = Size(412, 915);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var closetOpened = 0;
        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_bedroom',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            learnerLevel: CefrLevel.a1,
            money: 20,
            appearance: CreatorCatalog.defaultKidAppearance,
            unlockedBuildingIds: const {'family_house', 'town_square'},
          ),
        );

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                reduceMotion: true,
              ),
              spritePack: creators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledProps,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenCloset: () => closetOpened++,
              idleNudgeDelay: const Duration(hours: 1),
            ),
            surfaceSize: size,
          ),
        );
        await tester.pump();
        await tester.pump();

        expectNoRemovedHud();
        expect(
          tester
              .state<TownRoomScreenState>(find.byType(TownRoomScreen))
              .cameraZoom,
          2,
        );

        final clothesTarget = find.byKey(
          const ValueKey<String>('town_room_touch_area_ta_fh_bedroom_clothes'),
        );
        expect(clothesTarget.hitTestable(), findsOneWidget);

        await tester.tap(clothesTarget);
        await tester.pump();

        final closetButton = find.byKey(TownRoomKeys.closetActionButtonKey);
        expect(closetButton, findsOneWidget);
        await tester.tap(closetButton);
        await tester.pump();
        expect(closetOpened, 1);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
