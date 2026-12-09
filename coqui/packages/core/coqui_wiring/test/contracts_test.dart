import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

ReviewPair _pair(String word, {String scene = 'frente'}) => ReviewPair(
  word: word,
  say: 'esta_$word',
  scene: scene,
  yes: PictureSpec(cam: [52, 8, 180, 96]),
  no: PictureSpec(scene: 'sala', set: {'gente': 1}, cam: [44, 120, 180, 96]),
);

void main() {
  group('PictureRef.of', () {
    test(
      'a picture of a pair side takes the side\'s scene, else the pair\'s',
      () {
        final pair = ReviewPair(
          word: 'casa',
          say: 'esta_casa',
          scene: 'frente',
          yes: PictureSpec(cam: [52, 8, 180, 96]),
          no: PictureSpec(
            scene: 'sala',
            set: {'gente': 1},
            cam: [44, 120, 180, 96],
          ),
        );
        final yes = PictureRef.of(pair, pair.yes);
        expect(yes.scene, 'frente');
        expect(yes.cam, [52, 8, 180, 96]);
        final no = PictureRef.of(pair, pair.no);
        expect(no.scene, 'sala');
        expect(no.set, {'gente': 1});
      },
    );

    test('it names the picture "<word>.si" or "<word>.no"', () {
      final pair = _pair('abuela');
      expect(PictureRef.of(pair, pair.yes).name, 'abuela.si');
      expect(PictureRef.of(pair, pair.no).name, 'abuela.no');
    });

    test(
      'a copy of a side is told apart by its value; a stranger has no name',
      () {
        final pair = _pair('cierra');
        expect(
          PictureRef.of(pair, PictureSpec(cam: [52, 8, 180, 96])).name,
          'cierra.si',
        );
        expect(
          PictureRef.of(
            pair,
            PictureSpec(
              scene: 'sala',
              set: {'gente': 1},
              cam: [44, 120, 180, 96],
            ),
          ).name,
          'cierra.no',
        );
        expect(
          PictureRef.of(pair, PictureSpec(cam: [1, 2, 3, 4])).name,
          isNull,
        );
      },
    );
  });

  group('PictureRef equality', () {
    PictureRef ref({
      String scene = 'frente',
      Map<String, dynamic> set = const {},
      List<num> cam = const [52, 8, 180, 96],
      String? name,
    }) => PictureRef(scene: scene, set: set, cam: cam, name: name);

    test('the same scene, set, cam and name are equal, with the same hash', () {
      final a = ref(
        set: {
          'a': 1,
          'b': [1, 2],
        },
        name: 'x.si',
      );
      final b = ref(
        set: {
          'b': [1, 2],
          'a': 1.0,
        },
        cam: [52.0, 8, 180, 96.0],
        name: 'x.si',
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect({a, b}.length, 1);
    });

    test('the name is part of it: abuela.si and cierra.no may share scene, state and view', () {
      final a = ref(name: 'abuela.si');
      final b = ref(name: 'cierra.no');
      expect(a, isNot(b));
      expect(ref(), isNot(ref(name: 'abuela.si')));
      expect({a, b}.length, 2);
    });

    test('the scene, the set and the cam are part of it', () {
      expect(ref(), isNot(ref(scene: 'sala')));
      expect(ref(), isNot(ref(set: {'gente': 1})));
      expect(ref(), isNot(ref(cam: [52, 8, 180, 97])));
      expect(ref(), isNot(ref(cam: [52, 8, 180])));
    });
  });

  group('PictureRef.ofLevel (nivel.js: nivelPanel)', () {
    final pairs = {
      for (final w in ['abuela', 'mamá', 'cierra']) w: _pair(w),
    };
    // nivel.js: {w:"abuela", s:1, p:[["abuela","si",166],["mamá","si"],["cierra","no",10],["cierra","no",238]]}
    final item = LevelItem(
      word: 'abuela',
      step: 1,
      pictures: [
        ['abuela', 'si', 166],
        ['mamá', 'si'],
        ['cierra', 'no', 10],
        ['cierra', 'no', 238],
      ],
    );
    // CW 96 x CH 106: a square-ish crop as wide as the camera is tall times 96 / 106.
    const w = 96 * 96 / 106;

    test('a crop centred on the given x, with the pair\'s scene and view', () {
      final r = PictureRef.ofLevel(item, 0, pairs: pairs);
      expect(r.scene, 'frente');
      expect(r.set, isEmpty);
      expect(r.cam[0], closeTo(166 - w / 2, 1e-9));
      expect(r.cam[1], 8);
      expect(r.cam[2], closeTo(w, 1e-9));
      expect(r.cam[3], 96);
      expect(r.name, 'nivel.abuela.0');
    });

    test('with no x it is centred on the middle of the pair\'s camera', () {
      final r = PictureRef.ofLevel(item, 1, pairs: pairs);
      expect(r.cam[0], closeTo(52 + 90 - w / 2, 1e-9));
      expect(r.name, 'nivel.abuela.1');
    });

    test('a "no" picture takes the pair\'s no side, scene and set', () {
      final r = PictureRef.ofLevel(item, 2, pairs: pairs);
      expect(r.scene, 'sala');
      expect(r.set, {'gente': 1});
      expect(r.cam[1], 120);
      expect(r.name, 'nivel.abuela.2');
    });

    test('the crop stays inside the scene: 0 at the left, sceneWidth - width at the right', () {
      expect(PictureRef.ofLevel(item, 2, pairs: pairs).cam[0], 0);
      expect(
        PictureRef.ofLevel(item, 3, pairs: pairs).cam[0],
        closeTo(240 - w, 1e-9),
      );
      expect(
        PictureRef.ofLevel(item, 3, pairs: pairs, sceneWidth: 300).cam[0],
        closeTo(238 - w / 2, 1e-9),
      );
    });

    test('each picture of an item has its own name', () {
      final names = {
        for (var i = 0; i < 4; i++)
          PictureRef.ofLevel(item, i, pairs: pairs).name,
      };
      expect(names, {
        'nivel.abuela.0',
        'nivel.abuela.1',
        'nivel.abuela.2',
        'nivel.abuela.3',
      });
      // And two of them, 2 and 3, share scene, set and view but not the crop: they are not equal.
      expect(
        PictureRef.ofLevel(item, 2, pairs: pairs),
        isNot(PictureRef.ofLevel(item, 3, pairs: pairs)),
      );
    });

    test(
      'a picture that is not there, or a pair that is missing, is an error',
      () {
        expect(
          () => PictureRef.ofLevel(item, 4, pairs: pairs),
          throwsArgumentError,
        );
        expect(
          () => PictureRef.ofLevel(item, -1, pairs: pairs),
          throwsArgumentError,
        );
        expect(
          () => PictureRef.ofLevel(item, 0, pairs: {'mamá': _pair('mamá')}),
          throwsArgumentError,
        );
      },
    );
  });

  group('PictureSource.of: width x height in picture pixels, no scale', () {
    test(
      'the signature is of(ref, {width = 196, height = 104, animated})',
      () async {
        final fake = _RecordingSource();
        final PictureSource source = fake;
        final ref = PictureRef(
          scene: 'frente',
          cam: [52, 8, 180, 96],
          name: 'abuela.si',
        );
        source.of(ref);
        source.of(ref, width: 96, height: 106, animated: true);
        await source.warm([ref]);
        expect(fake.calls, [(196, 104, false), (96, 106, true)]);
        expect(fake.warmed, [ref]);
      },
    );
  });

  group('Services fields', () {
    test('progressStores and availableCourses default safely', () {
      final entitlements = _StubEntitlements();
      final s = _stubServices(entitlements: entitlements);
      expect(identical(s.entitlements, entitlements), isTrue);
      expect(s.progressStores, isNull);
      expect(s.availableCourses, isEmpty);
    });

    test(
      'entitlements, progressStores, and availableCourses accept overrides',
      () {
        final entitlements = _StubEntitlements();
        final stores = _StubProgressStoreCollection();
        final courses = <CourseCatalog>[_StubCourseCatalog()];
        final s = _stubServices(
          entitlements: entitlements,
          progressStores: stores,
          availableCourses: courses,
        );
        expect(identical(s.entitlements, entitlements), isTrue);
        expect(identical(s.progressStores, stores), isTrue);
        expect(s.availableCourses, same(courses));
      },
    );
  });

  group('Services import seams', () {
    test('filePicker and bookFiles default to null', () {
      final s = _stubServices(entitlements: _StubEntitlements());
      expect(s.filePicker, isNull);
      expect(s.bookFiles, isNull);
    });

    test('filePicker and bookFiles pass through when given', () {
      final picker = _StubImportFilePicker();
      final files = _StubBookFileStore();
      final s = _stubServices(
        entitlements: _StubEntitlements(),
        filePicker: picker,
        bookFiles: files,
      );
      expect(identical(s.filePicker, picker), isTrue);
      expect(identical(s.bookFiles, files), isTrue);
    });

    test('import services and dictionary default to null', () {
      final direct = Services(
        progress: _StubProgressStore(),
        course: _StubCourseCatalog(),
        clips: _StubClipPlayer(),
        speech: _StubSpeechListener(),
        call: _StubCallSession(),
        nav: _StubAppNavigator(),
        clock: _StubClock(),
        rng: _StubRng(),
        haptics: _StubHaptics(),
        info: _StubAppInfo(),
        pictures: _RecordingSource(),
        storage: (_) => _StubKeyValueStore(),
        entitlements: _StubEntitlements(),
        phoneVoice: _StubPhoneVoice(),
      );
      expect(direct.scannedPages, isNull);
      expect(direct.webPages, isNull);
      expect(direct.shareInbox, isNull);
      expect(direct.phoneVoice, isA<_StubPhoneVoice>());
      expect(direct.dictionary, isNull);

      final s = _stubServices(entitlements: _StubEntitlements());
      expect(s.scannedPages, isNull);
      expect(s.webPages, isNull);
      expect(s.shareInbox, isNull);
      expect(s.phoneVoice, isNull);
    });

    test('scannedPages, webPages, and shareInbox pass through when given', () {
      final scanned = _StubScannedPageReader();
      final web = _StubWebPageFetcher();
      final inbox = _StubShareInbox();
      final s = _stubServices(
        entitlements: _StubEntitlements(),
        scannedPages: scanned,
        webPages: web,
        shareInbox: inbox,
      );
      expect(identical(s.scannedPages, scanned), isTrue);
      expect(identical(s.webPages, web), isTrue);
      expect(identical(s.shareInbox, inbox), isTrue);
    });
  });

  test('Services keeps the dictionary it is given', () {
    final dictionary = _StubWordDictionary();
    final s = _stubServices(
      entitlements: _StubEntitlements(),
      dictionary: dictionary,
    );
    expect(s.dictionary, same(dictionary));
  });

  group('Services optional feature fields', () {
    test('Town, video, and backup services default to null', () {
      final direct = Services(
        progress: _StubProgressStore(),
        course: _StubCourseCatalog(),
        clips: _StubClipPlayer(),
        speech: _StubSpeechListener(),
        call: _StubCallSession(),
        nav: _StubAppNavigator(),
        clock: _StubClock(),
        rng: _StubRng(),
        haptics: _StubHaptics(),
        info: _StubAppInfo(),
        pictures: _RecordingSource(),
        storage: (_) => _StubKeyValueStore(),
        entitlements: _StubEntitlements(),
      );
      expect(direct.townEngine, isNull);
      expect(direct.townPack, isNull);
      expect(direct.onTownRoomModeChanged, isNull);
      expect(direct.videoShelf, isNull);
      expect(direct.openExternalUrl, isNull);
      expect(direct.progressBackup, isNull);
      expect(direct.backupFileSaver, isNull);

      final s = _stubServices(entitlements: _StubEntitlements());
      expect(s.townEngine, isNull);
      expect(s.townPack, isNull);
    });

    test('townEngine and townPack pass through when given', () {
      final engine = _StubTownEngine();
      final pack = _StubTownPack();
      final s = _stubServices(
        entitlements: _StubEntitlements(),
        townEngine: engine,
        townPack: pack,
      );
      expect(identical(s.townEngine, engine), isTrue);
      expect(identical(s.townPack, pack), isTrue);
    });

    test('onTownRoomModeChanged passes through room and map modes', () {
      final modes = <bool>[];
      final s = _stubServices(
        entitlements: _StubEntitlements(),
        onTownRoomModeChanged: modes.add,
      );

      s.onTownRoomModeChanged!(true);
      s.onTownRoomModeChanged!(false);

      expect(modes, [true, false]);
    });

    test('videoShelf and openExternalUrl pass through when given', () {
      final shelf = _StubVideoShelfSource();
      Future<bool> open(Uri _) async => true;
      final s = _stubServices(
        entitlements: _StubEntitlements(),
        videoShelf: shelf,
        openExternalUrl: open,
      );
      expect(s.videoShelf, same(shelf));
      expect(s.openExternalUrl, same(open));
    });

    test('progressBackup and backupFileSaver pass through independently', () {
      final entitlements = _StubEntitlements();
      final backup = _StubProgressBackup();
      final saver = _StubBackupFileSaver();
      final withBackup = _stubServices(
        entitlements: entitlements,
        progressBackup: backup,
      );
      final withSaver = _stubServices(
        entitlements: entitlements,
        backupFileSaver: saver,
      );

      expect(withBackup.progressBackup, same(backup));
      expect(withBackup.backupFileSaver, isNull);
      expect(withSaver.progressBackup, isNull);
      expect(withSaver.backupFileSaver, same(saver));
    });
  });

  group('FeatureTab and FeatureModule', () {
    test('module exposes tab and route screen', () {
      final module = _StubFeatureModule();
      final services = _stubServices(entitlements: _StubEntitlements());

      expect(module.id, 'stub');
      final tab = module.tab(services);
      expect(tab, isNotNull);
      expect(tab!.id, 'stub');
      expect(tab.label, 'Stub');
      expect(tab.icon, Icons.star);
      expect(
        module.screenFor(const TabRoute('map'), services),
        isA<SizedBox>(),
      );
      expect(module.screenFor(const StoryRoute('intro'), services), isNull);
    });
  });
}

Services _stubServices({
  required Entitlements entitlements,
  ProgressStoreCollection? progressStores,
  List<CourseCatalog> availableCourses = const [],
  ProgressBackup? progressBackup,
  BackupFileSaver? backupFileSaver,
  ImportFilePicker? filePicker,
  BookFileStore? bookFiles,
  ScannedPageReader? scannedPages,
  WebPageFetcher? webPages,
  ShareInbox? shareInbox,
  WordDictionary? dictionary,
  TownEngine? townEngine,
  TownPack? townPack,
  void Function(bool inRoom)? onTownRoomModeChanged,
  VideoShelfSource? videoShelf,
  ExternalUrlOpener? openExternalUrl,
}) => Services(
  progress: _StubProgressStore(),
  course: _StubCourseCatalog(),
  clips: _StubClipPlayer(),
  speech: _StubSpeechListener(),
  call: _StubCallSession(),
  nav: _StubAppNavigator(),
  clock: _StubClock(),
  rng: _StubRng(),
  haptics: _StubHaptics(),
  info: _StubAppInfo(),
  pictures: _RecordingSource(),
  storage: (_) => _StubKeyValueStore(),
  entitlements: entitlements,
  progressStores: progressStores,
  availableCourses: availableCourses,
  progressBackup: progressBackup,
  backupFileSaver: backupFileSaver,
  filePicker: filePicker,
  bookFiles: bookFiles,
  scannedPages: scannedPages,
  webPages: webPages,
  shareInbox: shareInbox,
  dictionary: dictionary,
  townEngine: townEngine,
  townPack: townPack,
  onTownRoomModeChanged: onTownRoomModeChanged,
  videoShelf: videoShelf,
  openExternalUrl: openExternalUrl,
);

class _StubFeatureModule implements FeatureModule {
  @override
  String get id => 'stub';

  @override
  FeatureTab? tab(Services s) => FeatureTab(
    id: id,
    label: 'Stub',
    icon: Icons.star,
    builder: (_) => const SizedBox.shrink(),
  );

  @override
  Widget? screenFor(AppRoute route, Services s) =>
      route is TabRoute ? const SizedBox.shrink() : null;
}

/// Implements the contract with exactly its signature: it stops compiling if the signature changes.
class _RecordingSource implements PictureSource {
  final calls = <(int, int, bool)>[];
  final warmed = <PictureRef>[];

  @override
  Widget of(
    PictureRef ref, {
    int width = 196,
    int height = 104,
    bool animated = false,
  }) {
    calls.add((width, height, animated));
    return const SizedBox.shrink();
  }

  @override
  Future<void> warm(Iterable<PictureRef> refs) async => warmed.addAll(refs);
}

class _StubProgressStore implements ProgressStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubCourseCatalog implements CourseCatalog {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubClipPlayer implements ClipPlayer {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubSpeechListener implements SpeechListener {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubCallSession implements CallSession {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubAppNavigator implements AppNavigator {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubClock implements Clock {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubRng implements Rng {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubHaptics implements Haptics {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubAppInfo implements AppInfo {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubKeyValueStore implements KeyValueStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubEntitlements implements Entitlements {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubProgressStoreCollection implements ProgressStoreCollection {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubImportFilePicker implements ImportFilePicker {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubBookFileStore implements BookFileStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubScannedPageReader implements ScannedPageReader {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubWebPageFetcher implements WebPageFetcher {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubShareInbox implements ShareInbox {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubPhoneVoice extends Fake implements PhoneVoice {}

class _StubWordDictionary extends Fake implements WordDictionary {}

class _StubVideoShelfSource extends Fake implements VideoShelfSource {}

class _StubProgressBackup extends Fake implements ProgressBackup {}

class _StubBackupFileSaver extends Fake implements BackupFileSaver {}

class _StubTownEngine implements TownEngine {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubTownPack implements TownPack {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
