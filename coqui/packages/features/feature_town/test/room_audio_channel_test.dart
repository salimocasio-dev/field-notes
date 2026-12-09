import 'dart:async';

import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:flutter_test/flutter_test.dart';

import 'room_audio_channel_fakes.dart';

void main() {
  late ControlledClipPlayer clips;
  late Set<String> unrecorded;
  late List<String> events;
  late RoomAudioChannel channel;

  setUp(() {
    clips = ControlledClipPlayer();
    unrecorded = <String>{};
    events = <String>[];
    channel = RoomAudioChannel(
      clips: clips,
      unrecordedClipIds: unrecorded,
      gap: const Duration(milliseconds: 1),
      onBeatStart: (beat, clipId, fallback) =>
          events.add('start:${beat.text}:$clipId:$fallback'),
      onSequenceEnd: () => events.add('end'),
    );
  });

  tearDown(() => channel.dispose());

  test('plays a three-beat sequence strictly in order with gaps', () async {
    unawaited(
      channel.say(const [
        RoomBeat(text: 'a', clipId: 'c1'),
        RoomBeat(text: 'b', clipId: 'c2'),
        RoomBeat(text: 'c', clipId: 'c3'),
      ]),
    );
    await settle();
    expect(clips.played, ['c1']);
    expect(channel.current?.text, 'a');
    expect(channel.currentClipId, 'c1');
    clips.finish('c1');
    await settle();
    expect(clips.played, ['c1', 'c2']);
    clips.finish('c2');
    await settle();
    expect(clips.played, ['c1', 'c2', 'c3']);
    clips.finish('c3');
    await settle();
    expect(clips.maxActive, 1);
    expect(channel.current, isNull);
    expect(events.last, 'end');
    expect(unrecorded, isEmpty);
  });

  test('a new say cancels the running and queued beats', () async {
    unawaited(
      channel.say(const [
        RoomBeat(text: 'a', clipId: 'c1'),
        RoomBeat(text: 'b', clipId: 'c2'),
      ]),
    );
    await settle();
    unawaited(channel.say(const [RoomBeat(text: 'z', clipId: 'c9')]));
    await settle();
    expect(clips.played, ['c1', 'c9']);
    clips.finish('c9');
    await settle();
    expect(clips.played, ['c1', 'c9']);
    expect(events.where((e) => e == 'end').length, 1);
    expect(clips.maxActive, 1);
  });

  test('an interrupted clip is not blacklisted', () async {
    unawaited(channel.say(const [RoomBeat(clipId: 'c1')]));
    await settle();
    channel.cancel();
    await settle();
    expect(unrecorded, isEmpty);
    expect(events.contains('end'), isFalse);
  });

  test('a play that returns false is not blacklisted', () async {
    unawaited(channel.say(const [RoomBeat(clipId: 'c1')]));
    await settle();
    clips.finish('c1', result: false);
    await settle();
    expect(unrecorded, isEmpty);
    expect(events.last, 'end');
  });

  test('a preload failure blacklists and plays the fallback', () async {
    clips.failing.add('c1');
    unawaited(
      channel.say(const [
        RoomBeat(text: 'a', clipId: 'c1', fallbackClipId: 'f1'),
      ]),
    );
    await settle();
    expect(unrecorded, {'c1'});
    expect(clips.played, ['f1']);
    expect(channel.currentClipId, 'f1');
    expect(events, contains('start:a:f1:true'));
  });

  test('an already unrecorded clip is skipped without a preload', () async {
    unrecorded.add('c1');
    unawaited(
      channel.say(const [RoomBeat(clipId: 'c1', fallbackClipId: 'f1')]),
    );
    await settle();
    expect(clips.played, ['f1']);
  });

  test('sayWordGloss queues behind active multi-beat dialogue without interrupting it', () async {
    unawaited(
      channel.say(const [
        RoomBeat(text: 'a', clipId: 'c1'),
        RoomBeat(text: 'b', clipId: 'c2'),
      ]),
    );
    await settle();
    unawaited(channel.sayWordGloss('g1'));
    await settle();
    expect(channel.current?.text, 'a');
    expect(clips.played, ['c1']);
    expect(clips.active, 1);

    clips.finish('c1');
    await settle();
    expect(channel.current?.text, 'b');
    expect(clips.played, ['c1', 'c2']);

    clips.finish('c2');
    await settle();
    expect(channel.current, isNull);
    expect(clips.played, ['c1', 'c2', 'g1']);
    expect(clips.active, 1);

    clips.finish('g1');
    await settle();
    expect(events.last, 'end');
    expect(unrecorded, isEmpty);
  });

  test('stopWordGloss during post-dialogue gap cancels queued word gloss and fires onSequenceEnd', () async {
    final gapChannel = RoomAudioChannel(
      clips: clips,
      unrecordedClipIds: unrecorded,
      gap: const Duration(milliseconds: 50),
      onSequenceEnd: () => events.add('end'),
    );
    addTearDown(gapChannel.dispose);

    unawaited(gapChannel.say(const [RoomBeat(text: 'a', clipId: 'c1')]));
    await settle(2);
    expect(clips.played, ['c1']);

    var glossDone = false;
    unawaited(gapChannel.sayWordGloss('g1').then((_) => glossDone = true));
    await settle(2);
    expect(glossDone, isFalse);

    clips.finish('c1');
    await settle(2);
    expect(clips.played, ['c1']);

    gapChannel.stopWordGloss();
    await Future<void>.delayed(const Duration(milliseconds: 60));

    expect(clips.played, ['c1']);
    expect(glossDone, isTrue);
    expect(events.where((e) => e == 'end').length, 1);
  });

  test('stopWordGloss during active trailing gloss stops clip and fires onSequenceEnd, while cancel suppresses it', () async {
    // Case 1: stopWordGloss while trailing gloss clip is actively playing.
    unawaited(channel.say(const [RoomBeat(text: 'a', clipId: 'c1')]));
    await settle();
    var glossDone = false;
    unawaited(channel.sayWordGloss('g1').then((_) => glossDone = true));
    await settle();

    clips.finish('c1');
    await settle();
    expect(clips.played, ['c1', 'g1']);
    expect(clips.activeIds, ['g1']);
    expect(events.where((e) => e == 'end'), isEmpty);

    channel.stopWordGloss();
    await settle();
    expect(clips.active, 0);
    expect(glossDone, isTrue);
    expect(events.where((e) => e == 'end').length, 1);

    // Case 2: cancel while trailing gloss clip is actively playing.
    events.clear();
    clips.played.clear();
    unawaited(channel.say(const [RoomBeat(text: 'b', clipId: 'c2')]));
    await settle();
    var canceledGlossDone = false;
    unawaited(channel.sayWordGloss('g2').then((_) => canceledGlossDone = true));
    await settle();

    clips.finish('c2');
    await settle();
    expect(clips.played, ['c2', 'g2']);
    expect(clips.activeIds, ['g2']);

    channel.cancel();
    await settle();
    expect(clips.active, 0);
    expect(canceledGlossDone, isTrue);
    expect(events.contains('end'), isFalse);
  });

  test('a one-shot with a failed preload is blacklisted, not played', () async {
    clips.failing.add('g1');
    unawaited(channel.playOneShotEffectClip('g1'));
    await settle();
    expect(unrecorded, {'g1'});
    expect(clips.played, isEmpty);
    unawaited(channel.playOneShotEffectClip('  '));
    await settle();
    expect(clips.played, isEmpty);
  });

  test('guard false drops the rest without ending the sequence', () async {
    var allow = true;
    unawaited(
      channel.say([
        const RoomBeat(clipId: 'c1'),
        RoomBeat(clipId: 'c2', guard: () => allow),
        const RoomBeat(clipId: 'c3'),
      ]),
    );
    await settle();
    allow = false;
    clips.finish('c1');
    await settle();
    expect(clips.played, ['c1']);
    expect(events.contains('end'), isFalse);
    expect(channel.current, isNull);
  });

  test('a beat onStart runs before the channel onBeatStart', () async {
    final order = <String>[];
    final ordered = RoomAudioChannel(
      clips: clips,
      unrecordedClipIds: unrecorded,
      gap: const Duration(milliseconds: 1),
      onBeatStart: (beat, clipId, fallback) => order.add('beat-start'),
    );
    unawaited(
      ordered.say([
        RoomBeat(clipId: 'c1', onStart: () => order.add('on-start')),
      ]),
    );
    await settle();
    expect(order, ['on-start', 'beat-start']);
    ordered.dispose();
  });

  test('onStart runs when the beat becomes current', () async {
    final seen = <String>[];
    unawaited(
      channel.say([
        RoomBeat(text: 'a', clipId: 'c1', onStart: () => seen.add('a')),
        RoomBeat(text: 'b', clipId: 'c2', onStart: () => seen.add('b')),
      ]),
    );
    await settle();
    expect(seen, ['a']);
    clips.finish('c1');
    await settle();
    expect(seen, ['a', 'b']);
  });

  testWidgets('dispose during the gap leaves no pending timer', (tester) async {
    final widgetClips = ControlledClipPlayer();
    final widgetChannel = RoomAudioChannel(
      clips: widgetClips,
      unrecordedClipIds: <String>{},
      gap: const Duration(seconds: 30),
    );
    unawaited(
      widgetChannel.say(const [RoomBeat(clipId: 'a'), RoomBeat(clipId: 'b')]),
    );
    await tester.runAsync(() => settle(3));
    widgetClips.finish('a');
    await tester.runAsync(() => settle(3));
    widgetChannel.dispose();
    await tester.pump();
    expect(widgetClips.played, ['a']);
  });

  test('a beat whose onStart cancels never plays its clip', () async {
    unawaited(
      channel.say([RoomBeat(clipId: 'c1', onStart: () => channel.cancel())]),
    );
    await settle();
    expect(clips.played, isEmpty);
  });

  test('a beat whose onStart says another line never plays its own', () async {
    unawaited(
      channel.say([
        RoomBeat(
          clipId: 'c1',
          onStart: () =>
              unawaited(channel.say(const [RoomBeat(clipId: 'other')])),
        ),
      ]),
    );
    await settle();
    expect(clips.played, ['other']);
    expect(clips.maxActive, 1);
  });

  test('sayWordGloss on an unrecorded or failing clip fires zero onSequenceEnd events', () async {
    unrecorded.add('u1');
    unawaited(channel.sayWordGloss('u1'));
    await settle();
    expect(events, isEmpty);
    clips.failing.add('g1');
    unawaited(channel.sayWordGloss('g1'));
    await settle();
    expect(events, isEmpty);
    expect(clips.played, isEmpty);
  });

  test('standalone sayWordGloss with no active dialogue plays clip and fires zero onSequenceEnd events', () async {
    unawaited(channel.sayWordGloss('g1'));
    await settle();
    expect(clips.played, ['g1']);
    expect(clips.activeIds, ['g1']);
    expect(events, isEmpty);

    clips.finish('g1');
    await settle();
    expect(clips.active, 0);
    expect(events, isEmpty);
  });

  test('after dispose every call is a no-op', () async {
    channel.dispose();
    await channel.say(const [RoomBeat(clipId: 'c1')]);
    await channel.playOneShotEffectClip('c2');
    channel.cancel();
    expect(clips.played, isEmpty);
  });
}
