import 'dart:async';

/// Callback notified without arguments when an async prop reset completes.
typedef HousePropResetCallback = void Function();

/// Testable state controller for V3 interactive props across `family_house_*`.
///
/// Manages:
/// - Porch V3 full water & orange juice glasses (1-tap pickup, instant table
///   auto-refill, automatic return of wrong glass, zero bottle/pouring).
/// - Porch Quest 14 chair props (`umbrella`, `empty_glass`) and `door` /
///   `shutters` toggle + automatic reset when tapped during a check step.
/// - Kitchen `kitchen_guineo` (take & eat), Living `living_empty_glass` (pick up
///   & place on coffee table), Patio `patio_flowers` + big/small scaled balls
///   (bounce & swap), Bathroom `bathroom_sink` (wash), Bedroom `bedroom_bed`.
final class HousePropMechanics {
  HousePropMechanics({Map<String, String>? initialPropStates, this.heldItemId})
    : _props = Map<String, String>.from(initialPropStates ?? const {});

  final Map<String, String> _props;
  final Map<String, Timer> _resetTimers = {};
  final Map<String, Timer> _settleTimers = {};
  final Map<String, String> _pendingResetPreviousStates = {};

  /// Currently held canonical item id (for example `'item_water'`).
  String? heldItemId;

  /// Read-only view of current 3D `propStates`.
  Map<String, String> get propStates => Map.unmodifiable(_props);

  /// Enables the V3 side-table drink mode (full water glass + full juice
  /// glass, no water bottle, no empty drinking glass).
  void enablePorchV3Drinks() {
    _props['porch_v3_drinks'] = 'true';
    _props['porch_water_bottle'] = 'hidden';
  }

  /// Picks up either the full water glass or the full orange juice glass from
  /// the porch side table. Both glasses visually remain full on the table
  /// (auto-refill). Returns the picked-up item id or `null` if unknown.
  String? tapPorchDrinkGlass(String targetId) {
    enablePorchV3Drinks();
    switch (targetId) {
      case 'ta_fh_front_water':
      case 'porch_water_glass_full':
      case 'porch_water_bottle':
        heldItemId = 'item_water';
        return heldItemId;
      case 'ta_fh_front_juice':
      case 'porch_mama_juice':
      case 'porch_juice_glass_full':
        heldItemId = 'item_juice';
        return heldItemId;
      default:
        return null;
    }
  }

  /// Attempts to deliver [heldItemId] for [expectedItemId].
  ///
  /// Returns `true` when [heldItemId] matches [expectedItemId] and clears the
  /// hand. If the learner carries the wrong glass, automatically returns it to
  /// the side table (`heldItemId = null`) and returns `false`.
  bool deliverGlass({required String? expectedItemId}) {
    final held = heldItemId;
    if (held == null) return false;
    if (expectedItemId != null && held == expectedItemId) {
      heldItemId = null;
      return true;
    }
    returnWrongGlass();
    return false;
  }

  /// Returns a mismatched glass back to the auto-refilling table.
  void returnWrongGlass() {
    if (heldItemId == 'item_water' ||
        heldItemId == 'item_juice' ||
        heldItemId == 'item_drinking_glass') {
      heldItemId = null;
    }
  }

  /// Places or clears Quest 14 objects on Mami's porch chair.
  void placeQuest14ChairProps({bool umbrella = true, bool emptyGlass = true}) {
    _props['porch_umbrella'] = umbrella ? 'on_chair' : 'off';
    _props['porch_chair_empty_glass'] = emptyGlass ? 'on_chair' : 'off';
  }

  /// Picks up the umbrella resting on Mami's chair.
  bool tapPorchUmbrella() {
    if (_props['porch_umbrella'] != 'on_chair') return false;
    _props['porch_umbrella'] = 'picked_up';
    heldItemId = 'item_umbrella';
    return true;
  }

  /// Picks up the empty glass resting on Mami's chair.
  bool tapPorchChairEmptyGlass() {
    if (_props['porch_chair_empty_glass'] != 'on_chair') return false;
    _props['porch_chair_empty_glass'] = 'picked_up';
    heldItemId = 'item_drinking_glass';
    return true;
  }

  /// Toggles porch front door open/closed and returns the new state string.
  String togglePorchDoor() {
    final next = _props['porch_door'] == 'open' ? 'closed' : 'open';
    _props['porch_door'] = next;
    return next;
  }

  /// Toggles porch window shutters open/closed and returns the new state.
  String togglePorchShutters() {
    final next = _props['porch_shutters'] == 'closed' ? 'open' : 'closed';
    _props['porch_shutters'] = next;
    return next;
  }

  static const Duration _resetDelay = Duration(milliseconds: 550); // non-motion
  static const Duration _actionSettleDelay = Duration(
    milliseconds: 1200,
  ); // non-motion

  /// Handles tapping `porch_door` or `porch_shutters` as a wrong fixture during
  /// a comprehension check: toggles the fixture briefly, then auto-resets it
  /// back to its prior state after [resetAfter] and invokes [onReset].
  void tapFixtureDuringCheck(
    String fixtureId, {
    HousePropResetCallback? onReset,
    Duration resetAfter = _resetDelay,
  }) {
    if (fixtureId != 'porch_door' && fixtureId != 'porch_shutters') {
      return;
    }
    _resetTimers.remove(fixtureId)?.cancel();
    final previousState = _pendingResetPreviousStates.putIfAbsent(
      fixtureId,
      () => _props[fixtureId] ?? 'closed',
    );
    _props[fixtureId] = previousState == 'open' ? 'closed' : 'open';
    if (resetAfter == Duration.zero) {
      _pendingResetPreviousStates.remove(fixtureId);
      resetFixtureAfterWrongCheck(fixtureId, previousState: previousState);
      onReset?.call();
      return;
    }
    _resetTimers[fixtureId] = Timer(resetAfter, () {
      _resetTimers.remove(fixtureId);
      final restoreState =
          _pendingResetPreviousStates.remove(fixtureId) ?? previousState;
      resetFixtureAfterWrongCheck(fixtureId, previousState: restoreState);
      onReset?.call();
    });
  }

  /// Immediately resets [fixtureId] back to [previousState] (`'closed'` by default).
  void resetFixtureAfterWrongCheck(
    String fixtureId, {
    String previousState = 'closed',
  }) {
    if (fixtureId == 'porch_door' || fixtureId == 'porch_shutters') {
      _props[fixtureId] = previousState;
    }
  }

  /// Picks up the dining-table guineo in `family_house_kitchen`.
  bool takeKitchenGuineo() {
    if (heldItemId != null) return false;
    final cur = _props['kitchen_guineo'];
    if (cur != null && cur != 'on_table') return false;
    _props['kitchen_guineo'] = 'held';
    heldItemId = 'item_banana';
    return true;
  }

  /// Places the held guineo back onto the kitchen dining table.
  bool putKitchenGuineoOnTable() {
    if (heldItemId != 'item_banana') return false;
    _props['kitchen_guineo'] = 'on_table';
    heldItemId = null;
    return true;
  }

  /// Gives the held guineo to a present family NPC in the house.
  bool giveKitchenGuineo() {
    if (heldItemId != 'item_banana') return false;
    _props['kitchen_guineo'] = 'given';
    heldItemId = null;
    return true;
  }

  /// Eats the guineo when held or resting on the kitchen table.
  bool eatKitchenGuineo() {
    final cur = _props['kitchen_guineo'];
    if (heldItemId != 'item_banana' && cur != null && cur != 'on_table') {
      return false;
    }
    _props['kitchen_guineo'] = 'eaten';
    if (heldItemId == 'item_banana') heldItemId = null;
    return true;
  }

  /// Picks up the living room empty glass from the sofa.
  bool pickUpLivingEmptyGlass() {
    if (heldItemId != null) return false;
    final cur = _props['living_empty_glass'];
    if (cur == 'held' || cur == 'on_table' || cur == 'hidden') return false;
    _props['living_empty_glass'] = 'held';
    heldItemId = 'item_drinking_glass';
    return true;
  }

  /// Places the held empty glass onto the living room coffee table.
  bool putLivingEmptyGlassOnTable() {
    if (heldItemId != 'item_drinking_glass') return false;
    _props['living_empty_glass'] = 'on_table';
    heldItemId = null;
    return true;
  }

  /// Marks patio flowers as thirsty/droopy.
  void setPatioFlowersThirsty() => _props['patio_flowers'] = 'thirsty';

  /// Waters the patio flowers so they perk up cleanly.
  void waterPatioFlowers() => _props['patio_flowers'] = 'watered';

  String? _patioBallPropKey(String targetId) {
    if (targetId == 'ta_fh_patio_ball' || targetId == 'patio_ball_big') {
      return 'patio_ball_big';
    }
    if (targetId == 'ta_fh_patio_ball_small' ||
        targetId == 'patio_ball_small') {
      return 'patio_ball_small';
    }
    return null;
  }

  void _scheduleActionSettle(
    String propKey, {
    HousePropResetCallback? onSettled,
  }) {
    _settleTimers.remove(propKey)?.cancel();
    _settleTimers[propKey] = Timer(_actionSettleDelay, () {
      _settleTimers.remove(propKey);
      if (_props[propKey] == 'bouncing' || _props[propKey] == 'washing') {
        _props[propKey] = 'idle';
        onSettled?.call();
      }
    });
  }

  /// Triggers a bounce reaction on the big or small patio ball and auto-settles.
  void tapPatioBall(String targetId, {HousePropResetCallback? onSettled}) {
    final propKey = _patioBallPropKey(targetId);
    if (propKey == null) return;
    _props[propKey] = 'bouncing';
    _scheduleActionSettle(propKey, onSettled: onSettled);
  }

  /// Stops a patio ball bounce reaction.
  void settlePatioBall(String targetId) {
    final propKey = _patioBallPropKey(targetId);
    if (propKey == null) return;
    _settleTimers.remove(propKey)?.cancel();
    _props[propKey] = 'idle';
  }

  /// Swaps the world positions of the big and small patio balls.
  void swapPatioBalls() {
    final swapped = _props['patio_balls_swapped'] == 'true';
    _props['patio_balls_swapped'] = swapped ? 'false' : 'true';
  }

  /// Activates running water & soap suds at the bathroom sink and auto-settles.
  void washHandsAtSink({HousePropResetCallback? onSettled}) {
    _props['bathroom_sink'] = 'washing';
    _scheduleActionSettle('bathroom_sink', onSettled: onSettled);
  }

  /// Stops running water at the bathroom sink.
  void stopSinkWashing() {
    _settleTimers.remove('bathroom_sink')?.cancel();
    _props['bathroom_sink'] = 'idle';
  }

  /// Tucks the kid into bed in `family_house_bedroom`.
  void lieOnBedroomBed() => _props['bedroom_bed'] = 'tucked_in';

  /// Stands back up from the bed in `family_house_bedroom`.
  void standUpFromBedroomBed() => _props['bedroom_bed'] = 'idle';

  /// Aligns held-item state when entering a room with a persisted item.
  void syncFromHeld({String? itemId, String? propId}) {
    heldItemId = itemId;
    final guineo = _props['kitchen_guineo'];
    if (propId == 'kitchen_guineo' &&
        itemId == 'item_banana' &&
        guineo != 'eaten' &&
        guineo != 'given') {
      _props['kitchen_guineo'] = 'held';
    }
    if (propId == 'living_empty_glass' &&
        itemId == 'item_drinking_glass' &&
        _props['living_empty_glass'] != 'on_table') {
      _props['living_empty_glass'] = 'held';
    }
  }

  /// Clears transient animation states when leaving a room while keeping
  /// persistent prop states (`kitchen_guineo`, `living_empty_glass`, `patio_flowers`).
  void settleRoomVisitTransientStates() {
    _settleTimers.remove('patio_ball_big')?.cancel();
    _settleTimers.remove('patio_ball_small')?.cancel();
    _settleTimers.remove('bathroom_sink')?.cancel();
    if (_props['patio_ball_big'] == 'bouncing') {
      _props['patio_ball_big'] = 'idle';
    }
    if (_props['patio_ball_small'] == 'bouncing') {
      _props['patio_ball_small'] = 'idle';
    }
    if (_props['bathroom_sink'] == 'washing') {
      _props['bathroom_sink'] = 'idle';
    }
    if (_props['bedroom_bed'] == 'tucked_in') {
      _props['bedroom_bed'] = 'idle';
    }
  }

  /// Cancels any pending async fixture reset or settle timers (call on dispose/teardown).
  void dispose() {
    for (final timer in _resetTimers.values) {
      timer.cancel();
    }
    _resetTimers.clear();
    _pendingResetPreviousStates.clear();
    for (final timer in _settleTimers.values) {
      timer.cancel();
    }
    _settleTimers.clear();
  }

  /// Outcome of applying an inside-house V3 prop tap without an active script.
  ({
    bool persistHeld,
    String? heldItemId,
    String? heldPropId,
    bool heldCanDrink,
    String? clearedPropId,
    String? clearedItemId,
    String? seatId,
  })?
  applyInsideRoomTap(
    String touchAreaId, {
    String? currentHeldPropId,
    String? currentHeldItemId,
    String? heldLiquidId,
    HousePropResetCallback? onSettled,
  }) {
    syncFromHeld(itemId: currentHeldItemId, propId: currentHeldPropId);
    switch (touchAreaId) {
      case 'ta_fh_kitchen_banana':
        if (takeKitchenGuineo()) {
          return (
            persistHeld: true,
            heldItemId: 'item_banana',
            heldPropId: 'kitchen_guineo',
            heldCanDrink: false,
            clearedPropId: null,
            clearedItemId: null,
            seatId: null,
          );
        }
      case 'ta_fh_kitchen_table':
        if (heldItemId == 'item_banana' && putKitchenGuineoOnTable()) {
          return (
            persistHeld: true,
            heldItemId: null,
            heldPropId: null,
            heldCanDrink: false,
            clearedPropId: currentHeldPropId,
            clearedItemId: currentHeldItemId,
            seatId: null,
          );
        }
      case 'ta_fh_living_empty_glass':
        if (pickUpLivingEmptyGlass()) {
          return (
            persistHeld: true,
            heldItemId: 'item_drinking_glass',
            heldPropId: 'living_empty_glass',
            heldCanDrink: false,
            clearedPropId: null,
            clearedItemId: null,
            seatId: null,
          );
        }
      case 'ta_fh_living_table':
        if (heldItemId == 'item_drinking_glass' &&
            heldLiquidId == null &&
            putLivingEmptyGlassOnTable()) {
          return (
            persistHeld: true,
            heldItemId: null,
            heldPropId: null,
            heldCanDrink: false,
            clearedPropId: currentHeldPropId,
            clearedItemId: currentHeldItemId,
            seatId: null,
          );
        }
      case 'ta_fh_living_sofa':
        return (
          persistHeld: false,
          heldItemId: null,
          heldPropId: null,
          heldCanDrink: false,
          clearedPropId: null,
          clearedItemId: null,
          seatId: 'living_sofa_seat',
        );
      case 'ta_fh_living_chair':
        return (
          persistHeld: false,
          heldItemId: null,
          heldPropId: null,
          heldCanDrink: false,
          clearedPropId: null,
          clearedItemId: null,
          seatId: 'living_chair_seat',
        );
      case 'ta_fh_patio_flower':
        if (heldItemId == 'item_water') {
          waterPatioFlowers();
          heldItemId = null;
          return (
            persistHeld: true,
            heldItemId: null,
            heldPropId: null,
            heldCanDrink: false,
            clearedPropId: currentHeldPropId,
            clearedItemId: currentHeldItemId,
            seatId: null,
          );
        }
      case 'ta_fh_patio_ball':
      case 'ta_fh_patio_ball_small':
        tapPatioBall(touchAreaId, onSettled: onSettled);
      case 'ta_fh_bathroom_sink':
        washHandsAtSink(onSettled: onSettled);
      case 'ta_fh_bedroom_bed':
        lieOnBedroomBed();
        return (
          persistHeld: false,
          heldItemId: null,
          heldPropId: null,
          heldCanDrink: false,
          clearedPropId: null,
          clearedItemId: null,
          seatId: 'bedroom_bed_seat',
        );
    }
    return null;
  }
}
