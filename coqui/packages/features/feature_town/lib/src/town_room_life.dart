part of 'town_room_visuals.dart';

/// The life of a room: lights, steam, blades, notes, glints, need cues and doorway pulses.
extension _TownRoomLife on TownRoomVisualBundle {
  /// Pools of light, steam, turning blades, notes, glints, the need cues and the doorway pulse.
  void _addRoomLife({
    required List<TownSpriteActor> actors,
    required List<void Function()> pre,
    required List<void Function()> post,
    required PpEngine engine,
    required TownLight light,
    required List<({String? doorwayId, double x, double y, int dir})> chevrons,
    required Set<String> activeFlags,
    required int animTick,
    required ShadowCast Function(double, double, double) shadowAt,
    String? guidedDoorwayId,
  }) {
    // a switch the layout has (a `fan` overlay, a `light` named for a lamp) shows its state; without one, decor keeps going
    bool toggledOn(bool Function(String) looks) =>
        activeFlags.any((f) => f.startsWith('home_item_active_') && looks(f));
    TownOverlaySpec? switchOf(bool Function(TownOverlaySpec) is_) {
      for (final o in layout.dynamicOverlays) {
        if (is_(o)) return o;
      }
      return null;
    }

    bool fanOn() {
      final sw = switchOf((o) => o.kind == 'fan');
      if (sw == null) return true;
      return activeFlags.contains(sw.stateFlag) ||
          toggledOn((f) => f.contains('fan') || f.contains('cool'));
    }

    bool lampOn() {
      final sw = switchOf(
        (o) => o.kind == 'light' && o.stateFlag.contains('lamp'),
      );
      if (sw == null) {
        return activeFlags.contains(
              TownVisualFlags.timeBlockFlag(TownTimeBlock.evening),
            ) ||
            activeFlags.contains(
              TownVisualFlags.timeBlockFlag(TownTimeBlock.night),
            ) ||
            toggledOn((f) => f.contains('lamp') || f.contains('light'));
      }
      return activeFlags.contains(sw.stateFlag) ||
          toggledOn((f) => f.contains('lamp') || f.contains('light'));
    }

    bool radioOn() => activeFlags.any(
      (f) =>
          f.startsWith('home_item_active_') &&
          (f.contains('radio') || f.contains('music')),
    );
    bool bedOwned = false;
    for (final it in plan.flagged) {
      if (it.flag != null && activeFlags.contains(it.flag)) {
        actors.add(
          TownSpriteActor(
            id: 'flag_${it.flag}',
            sprite: TownRoomFx.lit(it.sprite, light),
            x: it.x * sx,
            y: it.y * sy + .5,
            shadow: it.surface == 0
                ? shadowAt(it.x * sx, it.y * sy, 0.3)
                : null,
          ),
        );
        if (it.flag == TownVisualFlags.needTired) bedOwned = true;
      }
    }
    for (final it in plan.items) {
      final r0 = it.rect;
      final r = (x: r0.x * sx, y: r0.y * sy, w: r0.w * sx, h: r0.h * sy);
      final ix = it.x * sx, iy = it.y * sy;
      switch (it.animation) {
        case 'lamp':
          if (lampOn()) {
            pre.add(
              () => TownRoomFx.pool(
                engine,
                ix,
                iy - it.sprite.h * sy * .4,
                46,
                const [255, 200, 120],
                strength: .9,
              ),
            );
          }
        case 'spin':
          post.add(
            () => TownRoomFx.fanBlades(
              engine,
              ix,
              r.y + r.h * .34,
              r.w * .3,
              fanOn() ? animTick : 0,
            ),
          );
        case 'steam':
          post.add(() => TownRoomFx.steam(engine, ix, r.y, animTick));
        case 'notes':
          if (radioOn()) {
            post.add(() => TownRoomFx.notes(engine, ix, r.y, animTick));
          }
        case 'fridge':
          if (activeFlags.contains(TownVisualFlags.needHungry)) {
            final open = _openFridges.putIfAbsent(
              it,
              () => TownRoomFx.openEmptyFridge(it.sprite),
            );
            actors.add(
              TownSpriteActor(
                id: 'fridge_open',
                sprite: TownRoomFx.lit(open, light),
                x: ix,
                y: iy + .5,
              ),
            );
          }
      }
      if (it.spriteId == 'ext_plaza_fountain') {
        post.add(
          () => TownRoomFx.glints(
            engine,
            r.x + r.w * .1,
            r.y + r.h * .3,
            r.w * .8,
            r.h * .5,
            animTick,
          ),
        );
      }
      if (it.spriteId == 'prop_bed' &&
          !bedOwned &&
          activeFlags.contains(TownVisualFlags.needTired) &&
          world != null) {
        final blanket = world!.sprite('prop_blanket_folded', width: 28);
        if (blanket != null) {
          actors.add(
            TownSpriteActor(
              id: 'bed_blanket',
              sprite: TownRoomFx.lit(blanket, light),
              x: ix,
              y: iy - 4,
            ),
          );
          final glint = TownRoomFx.moonGlint();
          final bob = (animTick % 10) < 5 ? 0.0 : -1.0;
          actors.add(
            TownSpriteActor(
              id: 'bed_moon',
              sprite: glint,
              x: ix + 10,
              y: iy - it.sprite.h * sy - 3 + bob,
            ),
          );
        }
      }
    }
    if (guidedDoorwayId != null) {
      ({String? doorwayId, double x, double y, int dir})? match;
      for (final c in chevrons) {
        if (c.doorwayId == guidedDoorwayId) {
          match = c;
          break;
        }
      }
      if (match != null) {
        final c = match;
        post.add(
          () => TownRoomFx.chevronPulse(engine, c.x, c.y, c.dir, animTick),
        );
      } else {
        for (final d in layout.doorways) {
          if (d.id != guidedDoorwayId) continue;
          final dcx = d.x + d.w / 2;
          final dcy = switch (d.direction) {
            TownDoorwayDirection.north => d.y + d.h + 10,
            TownDoorwayDirection.south || TownDoorwayDirection.exit => math.min(
              layout.sizeH - 12.0,
              d.y + d.h * 0.5,
            ),
            TownDoorwayDirection.east ||
            TownDoorwayDirection.west => d.y + d.h / 2,
          };
          final dir = switch (d.direction) {
            TownDoorwayDirection.north => 0,
            TownDoorwayDirection.east => 1,
            TownDoorwayDirection.south || TownDoorwayDirection.exit => 2,
            TownDoorwayDirection.west => 3,
          };
          post.add(
            () => TownRoomFx.chevronPulse(engine, dcx, dcy, dir, animTick),
          );
          break;
        }
      }
    }
  }
}
