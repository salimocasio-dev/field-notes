import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_library/src/motion.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/reading_home.dart';
import 'package:feature_library/src/story_generator.dart';
import 'package:feature_library/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart' show Rig, settle;

const List<String> _a1StoryIds35 = [
  'la-lluvia',
  'el-bizcocho',
  'donde-esta-el-pajaro',
  'el-jugo',
  'que-calor',
  'la-familia',
  'la-foto',
  'quien-eres-tu',
  'las-flores',
  'que-es-esto',
  'hasta-manana',
  'uno-dos-tres',
  'donde-esta-el-gato',
  'rapido-despacio',
  'la-bola',
  'arriba-abajo',
  'otra-vez',
  'pan-para-el-pato',
  'los-botes',
  'cual',
  'la-piragua',
  'senor-senora',
  'el-bebe-duerme',
  'la-mesa',
  'la-cuchara',
  'tengo-hambre',
  'arroz-con-habichuelas',
  'el-pollo-y-el-huevo',
  'cuidado',
  'no-hay-leche',
  'para-los-pajaros',
  'jugo-de-china',
  'que-quieres',
  'buen-provecho',
  'cafe-con-azucar',
];

const List<String> _a1LevelCheck149Words = [
  'casa',
  'puerta',
  'ventana',
  'abuela',
  'hola',
  'toca',
  'abre',
  'cierra',
  'sí',
  'no',
  'grande',
  'pequeña',
  'adiós',
  'silla',
  'se sienta',
  'vaso',
  'jugo',
  'agua',
  'toma',
  'quiero',
  'gracias',
  '¿cómo estás?',
  'bien',
  'mamá',
  'papá',
  'abuelo',
  'bebé',
  'familia',
  'hermano',
  'hermana',
  'él',
  'ella',
  'yo',
  'tú',
  'soy',
  'eres',
  'me llamo',
  'niño',
  'niña',
  'juega',
  'flor',
  'sol',
  'aquí',
  'allá',
  '¿qué es esto?',
  'amigo',
  'mira',
  'ven',
  'vamos',
  'hasta mañana',
  'parque',
  'perro',
  'camina',
  'corre',
  'espera',
  'uno',
  'dos',
  'tres',
  'gato',
  'árbol',
  'hay',
  '¿dónde está?',
  'rápido',
  'despacio',
  'bola',
  'tiene',
  'tira',
  'coge',
  'dame',
  'arriba',
  'abajo',
  'salta',
  'mi',
  'tu',
  'más',
  'otra vez',
  'pato',
  'pez',
  'pájaro',
  'nada',
  'vuela',
  'rojo',
  'azul',
  'verde',
  '¿de qué color?',
  'amarillo',
  'blanco',
  'negro',
  '¿cuál?',
  'hombre',
  'mujer',
  'come',
  'bebe',
  'señor',
  'señora',
  'joven',
  'viejo',
  'cansado',
  'contento',
  'triste',
  'duerme',
  'mesa',
  'plato',
  'taza',
  'pone',
  'cuchara',
  'tenedor',
  'cuchillo',
  'comida',
  'tengo hambre',
  'tengo sed',
  'listo',
  'cocina',
  'arroz',
  'habichuelas',
  'olla',
  'hace',
  'pollo',
  'huevo',
  'sal',
  'huele',
  'caliente',
  'frío',
  'cuidado',
  'ya',
  'leche',
  'queso',
  'no hay',
  'busca',
  'fruta',
  'guineo',
  'manzana',
  'pan',
  'china',
  'mantequilla',
  'lleno',
  'vacío',
  'quieres',
  '¿qué quieres?',
  'me gusta',
  'no me gusta',
  'buen provecho',
  'también',
  'rico',
  'todo',
  'café',
  'azúcar',
  'un poco',
  'mucho',
];

void _configurePhoneViewport(WidgetTester tester) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('exact 149 A1 Level Check words (etapa 3) unlock StoryGenerator.canWrite and generate all 8 Tengo sed drafts', () async {
    expect(_a1StoryIds35, hasLength(35));
    expect(_a1LevelCheck149Words, hasLength(149));
    expect(_a1LevelCheck149Words.toSet(), hasLength(149));

    expect(_a1LevelCheck149Words, isNot(contains('está')));
    expect(_a1LevelCheck149Words, isNot(contains('y')));
    expect(_a1LevelCheck149Words, isNot(contains('de')));
    expect(_a1LevelCheck149Words, isNot(contains('de nada')));
    expect(_a1LevelCheck149Words, isNot(contains('¿y tú?')));
    expect(_a1LevelCheck149Words, contains('¿dónde está?'));
    expect(_a1LevelCheck149Words, contains('tengo sed'));
    expect(_a1LevelCheck149Words, contains('no hay'));

    final generator = await StoryGenerator.load();
    final vocab = ReadingVocabulary([
      for (final w in _a1LevelCheck149Words)
        WordRecord(w: w, primera: 0, ear: SkillRecord(etapa: 3, presunta: 1)),
    ]);

    expect(
      generator.canWrite(vocabulary: vocab, due: const [], previous: const {}),
      isTrue,
    );

    final used = <String>{};
    while (true) {
      final draft = generator.generate(
        vocabulary: vocab,
        focus: const [],
        due: const [],
        previous: used,
        rng: Mulberry32(1),
      );
      if (draft == null) break;
      expect(draft.title, 'Tengo sed');
      expect(meetsReadingCoverage(readingCoverage(draft.body, vocab)), isTrue);
      expect(used.add(draft.body), isTrue);
    }

    expect(used, hasLength(8));
    expect(
      generator.canWrite(vocabulary: vocab, due: const [], previous: used),
      isFalse,
    );

    final etapa2Vocab = ReadingVocabulary([
      for (final w in _a1LevelCheck149Words)
        WordRecord(w: w, primera: 0, ear: SkillRecord(etapa: 2)),
    ]);
    expect(
      generator.canWrite(
        vocabulary: etapa2Vocab,
        due: const [],
        previous: const {},
      ),
      isFalse,
    );
    expect(
      generator.generate(
        vocabulary: etapa2Vocab,
        focus: const [],
        due: const [],
        previous: const {},
        rng: Mulberry32(1),
      ),
      isNull,
    );
  });

  testWidgets(
    'ReadingHome renders library-write-story (not library-slot-locked) after A1 Level Check 15/15 presume',
    (tester) async {
      _configurePhoneViewport(tester);
      final rig = Rig();
      rig.store.presume(_a1LevelCheck149Words, _a1StoryIds35, const []);

      await tester.pumpWidget(
        MaterialApp(home: ReadingHome(services: rig.services)),
      );
      await settle(tester);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('library-write-story')), findsOneWidget);
      expect(find.byKey(const Key('library-slot-locked')), findsNothing);
      expect(find.text(LibraryWording.newStoryLocked), findsNothing);

      await tester.tap(find.byKey(const Key('library-write-story')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('library-write-story-submit')));
      await tester.pumpAndSettle();
      await tester.pump(
        LibraryMotion.shelfInsertAfter +
            LibraryMotion.shelfInsertFadeDelay +
            NocheMotion.move,
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Tengo sed'), findsOneWidget);
    },
  );

  testWidgets(
    'ReadingHome re-evaluates _canWrite immediately when returning to Biblioteca after offstage Level Check presume (no reload)',
    (tester) async {
      _configurePhoneViewport(tester);
      final rig = Rig();
      final visible = ValueNotifier<bool>(true);
      addTearDown(visible.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: visible,
            builder: (context, isVisible, _) => Offstage(
              offstage: !isVisible,
              child: TickerMode(
                enabled: isVisible,
                child: ReadingHome(services: rig.services),
              ),
            ),
          ),
        ),
      );
      await settle(tester);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('library-slot-locked')), findsOneWidget);
      expect(find.text(LibraryWording.newStoryLocked), findsOneWidget);
      expect(find.byKey(const Key('library-write-story')), findsNothing);

      visible.value = false;
      await tester.pump();

      rig.store.presume(_a1LevelCheck149Words, _a1StoryIds35, const []);
      await tester.pump();
      await tester.pump();

      visible.value = true;
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('library-write-story')), findsOneWidget);
      expect(find.byKey(const Key('library-slot-locked')), findsNothing);
      expect(find.text(LibraryWording.newStoryLocked), findsNothing);

      await tester.tap(find.byKey(const Key('library-write-story')));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsOneWidget);
    },
  );
}
