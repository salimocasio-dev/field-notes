import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_title_caption.dart';
import 'package:flutter_test/flutter_test.dart';

class _Host implements RoomScreenHost {
  TownActivePrompt? prompt;

  @override
  bool get mounted => true;

  @override
  TownActivePrompt? get effectiveActivePrompt => prompt;

  @override
  void update(void Function() change) => change();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _almost = Duration(milliseconds: 50);

void main() {
  late _Host host;
  late RoomSession session;
  late RoomTitleCaption caption;

  void arm() {
    host = _Host();
    session = RoomSession();
    caption = RoomTitleCaption(host, session);
    addTearDown(() => caption.cancelTimers());
  }

  void caseOf(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        arm();
        await body(tester);
      });

  bool open() => caption.captionVisible && caption.captionMounted;
  bool chip() => !caption.captionVisible && caption.captionMounted;

  test('the hold is max(5.5 s, 3 s + 0.55 s a word)', () {
    expect(TownMotion.captionHold(0), const Duration(milliseconds: 5500));
    expect(TownMotion.captionHold(4), const Duration(milliseconds: 5500));
    expect(TownMotion.captionHold(5), const Duration(milliseconds: 5750));
    expect(TownMotion.captionHold(10), const Duration(milliseconds: 8500));
  });

  caseOf('a line that asks for nothing folds at the hold, then the chip '
      'lasts 8 s and goes', (tester) async {
    session.dialogueText = 'uno dos tres';
    caption.showCaption();
    final hold = TownMotion.captionHold(3);
    expect(hold, TownMotion.captionHoldFloor);
    await tester.pump(hold - _almost);
    expect(open(), isTrue);
    await tester.pump(_almost);
    expect(chip(), isTrue);

    await tester.pump(TownMotion.captionChipDisplay - _almost);
    expect(chip(), isTrue);
    await tester.pump(_almost);
    expect(caption.captionMounted, isFalse);
  });

  caseOf('a long line stays open for 3 s plus 0.55 s a word', (tester) async {
    session.dialogueText = List.filled(12, 'palabra').join(' ');
    caption.showCaption();
    final hold = TownMotion.captionHold(12);
    expect(hold, const Duration(milliseconds: 9600));
    await tester.pump(hold - _almost);
    expect(open(), isTrue);
    await tester.pump(_almost);
    expect(chip(), isTrue);
  });

  caseOf('a line that asks for an action waits for a call that changes '
      'the room', (tester) async {
    session.captionAsksForAction = true;
    session.dialogueText = 'toca la puerta';
    caption.showCaption();
    await tester.pump(const Duration(minutes: 5));
    expect(open(), isTrue);

    // A call that began from another line does not fold this one.
    caption.noteStateChange(caption.lineSerial - 1);
    expect(open(), isTrue);

    caption.noteStateChange(caption.lineSerial);
    expect(chip(), isTrue);
  });

  caseOf('a line that asks for an action stays open on a stray stage tap', (
    tester,
  ) async {
    session.captionAsksForAction = true;
    session.dialogueText = 'toca la puerta';
    caption.showCaption();
    await tester.pump(const Duration(minutes: 1));
    expect(open(), isTrue);
    caption.noteStageTap();
    expect(open(), isTrue);
  });

  caseOf('a stage tap leaves a line that asks nothing to its own hold', (
    tester,
  ) async {
    session.dialogueText = 'uno dos';
    caption.showCaption();
    caption.noteStageTap();
    expect(open(), isTrue);
  });

  caseOf('an open prompt holds the card open', (tester) async {
    host.prompt = TownActivePrompt(
      kind: TownPromptKind.listening,
      speakerId: 'mama',
      text: 'la mesa',
    );
    caption.showCaption();
    await tester.pump(const Duration(minutes: 1));
    expect(open(), isTrue);
  });

  caseOf('the chip reopens the card, which then folds again', (tester) async {
    session.dialogueText = 'uno dos';
    caption.showCaption();
    await tester.pump(TownMotion.captionHold(2));
    expect(chip(), isTrue);
    caption.reopen();
    expect(open(), isTrue);
    await tester.pump(TownMotion.captionHold(2));
    expect(chip(), isTrue);
  });

  caseOf('a word bubble freezes the fold; closing gives 6 s more', (
    tester,
  ) async {
    session.dialogueText = 'uno dos';
    caption.showCaption();
    await tester.pump(const Duration(seconds: 3));
    caption.freezeFold();
    await tester.pump(const Duration(minutes: 2));
    expect(open(), isTrue);

    caption.resumeFold();
    await tester.pump(TownMotion.captionResumeExtra - _almost);
    expect(open(), isTrue);
    await tester.pump(_almost);
    expect(chip(), isTrue);
  });

  caseOf('a new line starts the hold over', (tester) async {
    session.dialogueText = 'uno dos';
    caption.showCaption();
    await tester.pump(const Duration(seconds: 5));
    caption.showCaption();
    await tester.pump(const Duration(seconds: 5));
    expect(open(), isTrue);
    await tester.pump(const Duration(seconds: 1));
    expect(chip(), isTrue);
  });
}
