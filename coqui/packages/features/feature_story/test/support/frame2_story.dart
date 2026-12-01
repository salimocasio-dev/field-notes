// TEST-ONLY. A story at the fake frame-2 scene, and the sample course that has it, for the tests of the screen.
import 'screen_harness.dart';

/// The story's id; no story of the sample course has it.
const String frame2StoryId = 'prueba-cuadro';

Map<String, dynamic> _turn(String text) => {
  'who': 'tu',
  'text': text,
  'tu_turno': [
    {
      'palabra': text,
      'formas': [text],
    },
  ],
};

/// A line he says himself: the mic comes up and no card. A line is a turn once in a play: [otherTurnBeat] is a second.
const String turnBeat = 'turno', otherTurnBeat = 'otro_turno';

/// Three cards, and no turn.
const Map<String, dynamic> cardsBeat = {
  'elige': true,
  'kind': 'say',
  'options': ['a', 'b', 'c'],
  'line': 'pregunta',
};

/// Three cards, and a turn: the cards and the mic at once.
const Map<String, dynamic> cardsAndTurnBeat = {
  'elige': true,
  'kind': 'say',
  'options': ['a', 'b', 'c'],
  'said': {'a': 'ta', 'b': 'tb', 'c': 'tc'},
  'line': 'pregunta',
};

/// The sample course with a story of [beats] at the fake scene.
class Frame2Course extends EditedCourse {
  Frame2Course(this.beats) : super((id, f) {});

  final List<Object?> beats;

  @override
  Future<Map<String, dynamic>> story(String id) async {
    if (id != frame2StoryId) return super.story(id);
    return {
      'id': frame2StoryId,
      'title': 'Prueba',
      'scene': 'prueba',
      'dots': 5,
      'clips': <String, dynamic>{
        'turno': _turn('hola'),
        'otro_turno': _turn('adiós'),
        'ta': _turn('uno'),
        'tb': _turn('dos'),
        'tc': _turn('tres'),
        'pregunta': {'who': 'narr', 'text': 'Elige.'},
        'luis': {'who': 'narr', 'habla': 'luis', 'text': 'Luis: Hola.'},
      },
      'beats': beats,
      'final': <dynamic>[],
    };
  }
}
