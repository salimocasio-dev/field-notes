import 'package:feature_town/src/play/porch_room_script.dart';

/// Everything the porch remembers, and how it is written to and read from
/// `TownSave.worldFlags`.
final class PorchState {
  PorchState();

  /// Reads a saved payload: the current format, the older engine's `v: 1`, or a
  /// fresh state for anything else.
  factory PorchState.fromSave(Map<String, Object?> data) {
    final s = PorchState();
    if (data['v'] == 2) s._read(data);
    if (data['v'] == 1) s._migrate(data);
    return s;
  }

  bool doorUnlocked = false;
  bool doorOpen = false;
  bool knocked = false;
  bool shuttersOpen = false;

  /// `inside`, `at_window`, `porch` or `holding_door`.
  String abuelaAt = 'inside';

  /// Thing id in the kid's hand.
  String? held;
  int bottlePours = 3;
  bool glassWater = false;

  /// `juice`, `water` or `empty`.
  String juice = 'juice';
  bool kidDrank = false;
  bool mamaGotJuice = false;
  bool abuelaGotWater = false;
  bool kidSat = false;
  final Set<String> plantsBlooming = {};
  bool moustache = false;
  bool stoleJuice = false;
  bool mamaDiscovered = false;
  bool waterSwapped = false;
  int slams = 0;
  bool reopened = false;
  bool enteredLiving = false;

  /// Whether the first-entry line was said.
  bool entered = false;
  String mamaSpot = PorchRoomScript.mamaSpotId;
  int mamaRoutine = 0;
  bool windowChatSaid = false;

  /// Thing ids picked up at least once.
  final Set<String> pickedUp = {};

  /// Chair id while the kid sits.
  String? kidSeat;
  final Set<String> done = {};

  Map<String, Object?> toSave() => {
    'v': 2,
    'doorUnlocked': doorUnlocked,
    'doorOpen': doorOpen,
    'knocked': knocked,
    'shuttersOpen': shuttersOpen,
    'abuelaAt': abuelaAt,
    'held': held,
    'bottlePours': bottlePours,
    'glassWater': glassWater,
    'juice': juice,
    'kidDrank': kidDrank,
    'mamaGotJuice': mamaGotJuice,
    'abuelaGotWater': abuelaGotWater,
    'kidSat': kidSat,
    'plantsBlooming': _sorted(plantsBlooming),
    'moustache': moustache,
    'stoleJuice': stoleJuice,
    'mamaDiscovered': mamaDiscovered,
    'waterSwapped': waterSwapped,
    'slams': slams,
    'reopened': reopened,
    'enteredLiving': enteredLiving,
    'entered': entered,
    'mamaSpot': mamaSpot,
    'mamaRoutine': mamaRoutine,
    'windowChatSaid': windowChatSaid,
    'pickedUp': _sorted(pickedUp),
    'kidSeat': kidSeat,
    'done': _sorted(done),
  };

  void _read(Map<String, Object?> d) {
    bool flag(String key) => d[key] == true;
    int number(String key, int or) => _int(d[key]) ?? or;
    String text(String key, String or) => _text(d[key]) ?? or;
    doorUnlocked = flag('doorUnlocked');
    doorOpen = flag('doorOpen');
    knocked = flag('knocked');
    shuttersOpen = flag('shuttersOpen');
    abuelaAt = text('abuelaAt', abuelaAt);
    held = _text(d['held']);
    bottlePours = number('bottlePours', bottlePours);
    glassWater = flag('glassWater');
    juice = text('juice', juice);
    kidDrank = flag('kidDrank');
    mamaGotJuice = flag('mamaGotJuice');
    abuelaGotWater = flag('abuelaGotWater');
    kidSat = flag('kidSat');
    plantsBlooming.addAll(_strings(d['plantsBlooming']));
    moustache = flag('moustache');
    stoleJuice = flag('stoleJuice');
    mamaDiscovered = flag('mamaDiscovered');
    waterSwapped = flag('waterSwapped');
    slams = number('slams', slams);
    reopened = flag('reopened');
    enteredLiving = flag('enteredLiving');
    entered = flag('entered');
    mamaSpot = text('mamaSpot', mamaSpot);
    mamaRoutine = number('mamaRoutine', mamaRoutine);
    windowChatSaid = flag('windowChatSaid');
    pickedUp.addAll(_strings(d['pickedUp']));
    kidSeat = _text(d['kidSeat']);
    done.addAll(_strings(d['done']));
  }

  void _migrate(Map<String, Object?> d) {
    final flags = _map(d['flags']);
    final fixtures = _map(d['persistentFixtures']);
    final things = _map(d['persistentThings']);
    bool flag(String key) => flags[key] == true;
    Map<Object?, Object?> fixture(String id) => _map(fixtures[id]);
    done.addAll(_strings(d['doneQuestIds']));
    kidDrank = flag('kid_drank_water');
    mamaGotJuice = flag('mama_got_juice');
    abuelaGotWater = flag('abuela_got_water');
    kidSat = flag('kid_sat_porch');
    knocked = flag('knocked_front_door');
    stoleJuice = flag('stole_mama_juice');
    mamaDiscovered = flag('mama_discovered_juice_prank');
    waterSwapped = flag('prank_swapped_water');
    reopened = flag('shutter_prank_reopened');
    enteredLiving = flag('entered_living_room');
    final catches = _int(
      _map(d['counters'])['trouble_catches:slam_shutters_on_chat'],
    );
    slams = flag('shutter_prank_closed_twice')
        ? 2
        : ((catches ?? 0) >= 1 ? 1 : 0);
    final door = fixture(PorchRoomScript.doorFixtureId);
    doorOpen = door['state'] == 'open';
    doorUnlocked = door['locked'] == false || d['doorUnlocked'] == true;
    shuttersOpen =
        fixture(PorchRoomScript.shuttersFixtureId)['state'] == 'open';
    plantsBlooming.addAll(
      PorchRoomScript.plantIds.where((p) => fixture(p)['state'] == 'blooming'),
    );
    final bottle = _map(things[PorchRoomScript.waterBottleId]);
    bottlePours = _int(bottle['poursLeft']) ?? bottlePours;
    glassWater =
        _map(things[PorchRoomScript.waterGlassId])['liquidId'] == 'water';
    final mamaJuice = things[PorchRoomScript.mamaJuiceId];
    if (mamaJuice is Map) juice = _text(mamaJuice['liquidId']) ?? 'empty';
    final abuela = _map(_map(d['guests'])[PorchRoomScript.guestAbuelaId]);
    abuelaAt = _text(abuela['location']) ?? abuelaAt;
    held = _text(d['heldThingId']);
    moustache = _strings(d['activeCosmetics'])
        .contains(PorchRoomScript.cosmeticJuiceMoustache);
    if (done.contains(PorchRoomScript.questCallAbuelaId)) {
      doorUnlocked = true;
      doorOpen = true;
    }
    entered = d['hasEntered'] == true || done.isNotEmpty;
    windowChatSaid = done.contains(PorchRoomScript.questEveryoneThirstyId);
  }

  static List<String> _sorted(Set<String> values) => values.toList()..sort();
  static String? _text(Object? value) => value is String ? value : null;
  static int? _int(Object? value) => value is num ? value.toInt() : null;
  static Map<Object?, Object?> _map(Object? value) =>
      value is Map ? value : const {};
  static Iterable<String> _strings(Object? value) =>
      value is List ? value.whereType<String>() : const [];
}
