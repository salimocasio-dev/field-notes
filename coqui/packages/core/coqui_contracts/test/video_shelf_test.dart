import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

class _FakeVideoShelfSource implements VideoShelfSource {
  VideoShelfData _shelf = VideoShelfData.empty;
  final _controller = StreamController<void>.broadcast();

  void update(VideoShelfData data) {
    _shelf = data;
    _controller.add(null);
  }

  @override
  VideoShelfData get shelf => _shelf;

  @override
  Stream<void> get changes => _controller.stream;
}

VideoShelfCard card({
  String id = 'abcdefghijk',
  VideoShelfKind kind = VideoShelfKind.video,
  String? openVideoId = 'abcdefghijk',
  int? watchedSeconds = 30,
  bool suggested = false,
}) => VideoShelfCard(
  id: id,
  kind: kind,
  title: 'Title',
  openVideoId: openVideoId,
  watchedSeconds: watchedSeconds,
  suggested: suggested,
);

void main() {
  group('VideoShelfCard', () {
    test('defaults', () {
      const c = VideoShelfCard(id: 'x', kind: VideoShelfKind.playlist);
      expect(c.title, '');
      expect(c.suggested, isFalse);
      expect(c.thumbnailVideoId, isNull);
      expect(c.openVideoId, isNull);
      expect(c.playlistId, isNull);
      expect(c.durationSeconds, isNull);
      expect(c.watchedSeconds, isNull);
      expect(c.totalMinutes, isNull);
      expect(c.watchedMinutes, isNull);
      expect(c.videoCount, isNull);
      expect(c.watchedCount, isNull);
      expect(c.cefrLevel, isNull);
      expect(c.accent, isNull);
    });

    test('identical fields are equal with equal hashCode', () {
      expect(card(), card());
      expect(card().hashCode, card().hashCode);
    });

    test('changing a field breaks equality', () {
      final base = card();
      expect(base, isNot(card(id: 'other')));
      expect(base, isNot(card(kind: VideoShelfKind.playlist)));
      expect(base, isNot(card(openVideoId: 'zzzzzzzzzzz')));
      expect(base, isNot(card(openVideoId: null)));
      expect(base, isNot(card(watchedSeconds: 31)));
      expect(base, isNot(card(suggested: true)));
    });

    test('toString names the type and the id', () {
      final text = card(id: 'abc123').toString();
      expect(text, contains('VideoShelfCard('));
      expect(text, contains('abc123'));
    });
  });

  group('VideoShelfData', () {
    test('deep equality over separately built lists', () {
      final a = VideoShelfData(
        cards: [
          card(),
          card(id: 'b'),
        ],
        hasSaved: true,
      );
      final b = VideoShelfData(
        cards: [
          card(),
          card(id: 'b'),
        ],
        hasSaved: true,
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('differs on hasSaved', () {
      expect(
        VideoShelfData(cards: [card()], hasSaved: true),
        isNot(VideoShelfData(cards: [card()], hasSaved: false)),
      );
    });

    test('differs on card order', () {
      expect(
        VideoShelfData(
          cards: [
            card(),
            card(id: 'b'),
          ],
          hasSaved: true,
        ),
        isNot(
          VideoShelfData(
            cards: [
              card(id: 'b'),
              card(),
            ],
            hasSaved: true,
          ),
        ),
      );
    });

    test('empty has no cards and nothing saved', () {
      expect(VideoShelfData.empty.cards, isEmpty);
      expect(VideoShelfData.empty.hasSaved, isFalse);
    });
  });

  group('VideoShelfSource', () {
    test(
      'shelf returns what was set and changes emits after an update',
      () async {
        final source = _FakeVideoShelfSource();
        expect(source.shelf, VideoShelfData.empty);

        final fired = source.changes.first;
        final data = VideoShelfData(cards: [card()], hasSaved: true);
        source.update(data);
        await fired;
        expect(source.shelf, data);
      },
    );
  });
}
