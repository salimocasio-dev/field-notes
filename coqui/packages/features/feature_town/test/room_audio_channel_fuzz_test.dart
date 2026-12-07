import 'dart:async';
import 'dart:math';

import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:flutter_test/flutter_test.dart';

import 'room_audio_channel_fakes.dart';

void main() {
  test(
    '500 random operations keep one voice and never blacklist plays',
    () async {
      final rng = Random(1061);
      final clips = ControlledClipPlayer();
      final unrecorded = <String>{};
      final channel = RoomAudioChannel(
        clips: clips,
        unrecordedClipIds: unrecorded,
        gap: const Duration(milliseconds: 1),
      );
      final ids = [for (var i = 0; i < 12; i++) 'clip$i'];
      final failing = {'clip0', 'clip5'};
      final slow = ['clip3', 'clip7'];
      clips.failing.addAll(failing);
      clips.slowPreload.addAll(slow);

      String pick() => ids[rng.nextInt(ids.length)];

      for (var op = 0; op < 500; op++) {
        final r = rng.nextInt(100);
        if (r < 35) {
          final n = 1 + rng.nextInt(4);
          unawaited(
            channel.say([
              for (var i = 0; i < n; i++)
                RoomBeat(
                  clipId: pick(),
                  fallbackClipId: rng.nextBool() ? pick() : null,
                ),
            ]),
          );
        } else if (r < 50) {
          unawaited(channel.sayWordGloss(pick()));
        } else if (r < 60) {
          unawaited(channel.playOneShotEffectClip(pick()));
        } else if (r < 70) {
          channel.cancel();
        } else if (r < 85) {
          if (clips.active > 0) {
            clips.finish(clips.activeIds.first, result: rng.nextBool());
          }
        } else if (r < 92) {
          clips.releasePreload(slow[rng.nextInt(slow.length)]);
        } else {
          await settle(2);
        }
        expect(clips.active, lessThanOrEqualTo(1));
      }

      for (var i = 0; i < 60; i++) {
        clips.releaseAllPreloads();
        await settle(3);
        clips.finishAll();
      }
      await settle();
      expect(clips.maxActive, lessThanOrEqualTo(1));
      expect(clips.active, 0);
      expect(
        unrecorded.difference(clips.preloadFailuresReported.toSet()),
        isEmpty,
      );
      expect(unrecorded.difference(failing), isEmpty);

      // An uninterrupted sequence after all that plays in beat order.
      clips.played.clear();
      final order = ['clip1', 'clip2', 'clip4', 'clip6'];
      unawaited(channel.say([for (final c in order) RoomBeat(clipId: c)]));
      for (final c in order) {
        await settle(3);
        expect(clips.activeIds, [c]);
        clips.finish(c, result: rng.nextBool());
      }
      await settle(3);
      expect(clips.played, order);
      expect(clips.maxActive, 1);
      channel.dispose();
    },
  );
}
