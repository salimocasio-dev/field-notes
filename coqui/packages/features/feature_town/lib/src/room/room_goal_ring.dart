import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/quests/town_quest_sheet.dart';
import 'package:feature_town/src/room/room_hud_focus.dart';
import 'package:feature_town/src/town_item_icons.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// The goal ring of a scripted room: which quest it shows, and the button.
abstract final class RoomGoalRing {
  /// The first open quest that is no prank, else the first open one. A quest
  /// without a sentence in [pack] cannot be shown, so it is passed over.
  static QuestCard? primaryOf(
    List<QuestCard> cards,
    TownPack pack, {
    CharacterSex learnerSex = CharacterSex.male,
  }) {
    final open = [
      for (final c in cards)
        if (!c.isDone &&
            (c.iconOnly ||
                TownQuestCardItem.resolveCardTitle(
                      c.labelKey,
                      pack,
                      learnerSex: learnerSex,
                    ) !=
                    null))
          c,
    ];
    for (final c in open) {
      if (!c.isCheeky) return c;
    }
    return open.isEmpty ? null : open.first;
  }

  /// The button for [roomHost]'s primary open quest (or [justDone]).
  static Widget? buttonForHost({
    required RoomScriptHost roomHost,
    required QuestCard? justDone,
    required TownItemIcons? icons,
    required VoidCallback onPressed,
  }) => button(
    card: primaryOf(
      roomHost.script.quests,
      roomHost.pack,
      learnerSex: roomHost.learnerSex,
    ),
    justDone: justDone,
    pack: roomHost.pack,
    icons: icons,
    onPressed: onPressed,
    learnerSex: roomHost.learnerSex,
  );

  /// The button for [card], or null when there is no card to show. While
  /// [justDone] is set it shows that quest with a full green ring.
  static Widget? button({
    required QuestCard? card,
    required QuestCard? justDone,
    required TownPack pack,
    required TownItemIcons? icons,
    required VoidCallback onPressed,
    CharacterSex learnerSex = CharacterSex.male,
  }) {
    final shown = justDone ?? card;
    if (shown == null) return null;
    final sentence = shown.iconOnly
        ? ''
        : (TownQuestCardItem.resolveCardTitle(
                shown.labelKey,
                pack,
                learnerSex: learnerSex,
              ) ??
              '');
    final total = math.max(1, shown.stepsTotal);
    final done = justDone != null
        ? total
        : shown.stepsDone.clamp(0, total).toInt();
    final first = shown.iconItemIds.isEmpty ? null : shown.iconItemIds.first;
    final sprite = first == null ? null : icons?[first];
    return RoomHudFocus(
      onActivate: onPressed,
      child: TownGoalRingButton(
        key: TownRoomKeys.goalRingKey,
        completedSteps: done,
        totalSteps: total,
        completed: justDone != null,
        semanticLabel: justDone != null
            ? TownWording.goalRingDoneSemantic(sentence)
            : TownWording.goalRingSemantic(sentence),
        onPressed: onPressed,
        child: sprite != null
            ? SizedBox.square(
                dimension: 24,
                child: PixelView(
                  pixels: sprite.px,
                  width: sprite.w,
                  height: sprite.h,
                ),
              )
            : NocheIcon(
                switch (first) {
                  'need_hungry' => TownIcons.hungry,
                  'replay' => NocheIcons.replay,
                  _ => NocheIcons.clipboard,
                },
                size: 20,
                color: NocheColors.next,
              ),
      ),
    );
  }
}
