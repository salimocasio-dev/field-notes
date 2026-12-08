/// The Videos hub: paste a link, videos suggested for the learner's level, and
/// the saved shelf. No player here; a tap opens [VideoRoute].
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/src/learner.dart';
import 'package:feature_video/src/playlist_place.dart';
import 'package:feature_video/src/playlist_screen.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/transcript_scorer.dart';
import 'package:feature_video/src/transcripts/transcript_store.dart';
import 'package:feature_video/src/video_feed.dart';
import 'package:feature_video/src/video_shelf.dart';
import 'package:feature_video/src/wording.dart';
import 'package:feature_video/src/youtube_urls.dart';
import 'package:material_ui/material_ui.dart';

/// Reads the transcript at an asset path; null: none.
typedef TranscriptLoader = Future<String?> Function(String asset);

class VideosScreen extends StatefulWidget {
  const VideosScreen({
    super.key,
    required this.services,
    this.loadTranscript,
    this.playlists,
    this.enablePending = kEnablePendingPermissionPlaylists,
    this.personalUseTranscripts = kPersonalUseTranscripts,
    this.openExternalUrl,
  });

  final Services services;

  /// Reads transcripts for scoring; null: no transcripts, so no scores.
  final TranscriptLoader? loadTranscript;

  /// Where playlists are read from; null: [kPlaylists]. Tests give their own.
  final List<Playlist>? playlists;

  /// Tests flip the master switch here; the app uses the constant.
  final bool enablePending;

  /// Build-time switch gating bundled transcripts for
  /// `personalUsePendingPermission` playlists; tests override here.
  final bool personalUseTranscripts;

  /// Opens external YouTube links; null: copies URL to clipboard.
  final ExternalUrlOpener? openExternalUrl;

  @override
  State<VideosScreen> createState() => _VideosScreenState();
}

class _VideosScreenState extends State<VideosScreen> {
  final _link = TextEditingController();
  String _lastLink = '';
  late final VideoShelf _shelf;
  late final TranscriptStore _transcripts;
  late final PlaylistPlaceStore _places;
  List<SavedItem> _saved = const [];
  String? _openPlaylistId;
  String? _line;
  bool _linkHasText = false;
  final Map<String, double> _percents = {};
  bool _disposed = false;

  Services get _s => widget.services;
  List<Playlist> get _all => widget.playlists ?? kPlaylists;

  @override
  void initState() {
    super.initState();
    final store = _s.storage(videoStorageSpace);
    _shelf = VideoShelf(store);
    _transcripts = TranscriptStore(store);
    _places = PlaylistPlaceStore(store);
    _saved = _shelf.read();
    final ret = takePlaylistNavReturn(_s.nav);
    if (ret != null) {
      _openPlaylistId = ret.playlistId;
    }
    _lastLink = _link.text;
    _link.addListener(() {
      final changed = _link.text != _lastLink;
      _lastLink = _link.text;
      if (!changed) return;
      final has = _link.text.trim().isNotEmpty;
      if (has != _linkHasText || _line != null) {
        setState(() {
          _linkHasText = has;
          _line = null;
        });
      }
    });
    unawaited(_score());
  }

  @override
  void dispose() {
    _disposed = true;
    _link.dispose();
    super.dispose();
  }

  List<Playlist> get _enabled =>
      enabledPlaylists(all: _all, enablePending: widget.enablePending);

  /// Scores every transcribed video of the enabled playlists; a playlist
  /// keeps its best score.
  Future<void> _score() async {
    final load = widget.loadTranscript;
    final normalize = _s.course.language.normalize;
    final scorer = TranscriptScorer(
      normalize: normalize,
      knownWords: knownWordsFrom(_s.progress.words, normalize),
      seenWords: seenWordsFrom(_s.progress.words, normalize),
    );
    final found = <String, double>{};
    for (final p in _enabled) {
      final texts = await _loadPlaylistTexts(p, load);
      if (_disposed || !mounted) return;
      ComprehensionScore? best;
      for (final text in texts) {
        if (text == null || text.trim().isEmpty) continue;
        final sc = scorer.scoreSubtitles(text);
        if (best == null ||
            sc.distanceFromSweetSpot < best.distanceFromSweetSpot) {
          best = sc;
        }
      }
      if (best != null) found[p.id] = best.knownPercent;
    }
    if (_disposed || !mounted) return;
    setState(() => _percents.addAll(found));
  }

  /// Loads cached and bundled transcripts for [p] with bounded concurrency
  /// so large playlists score quickly without serial asset round-trips.
  Future<List<String?>> _loadPlaylistTexts(
    Playlist p,
    TranscriptLoader? load,
  ) async {
    const batchSize = 8;
    final results = List<String?>.filled(p.items.length, null);
    final pending = <({int index, String asset})>[];
    for (var i = 0; i < p.items.length; i++) {
      final v = p.items[i];
      final cached = _transcripts.read(v.videoId);
      if (cached != null) {
        results[i] = cached;
      } else {
        final asset = bundledTranscriptAssetFor(
          p,
          v,
          personalUseTranscripts: widget.personalUseTranscripts,
        );
        if (asset != null && load != null) {
          pending.add((index: i, asset: asset));
        }
      }
    }
    if (load == null || pending.isEmpty) return results;
    for (var start = 0; start < pending.length; start += batchSize) {
      if (_disposed || !mounted) return results;
      final end = math.min(start + batchSize, pending.length);
      final batch = pending.sublist(start, end);
      final loaded = await Future.wait<String?>([
        for (final item in batch)
          () async {
            try {
              return await load(item.asset);
            } on Object {
              return null; // a failing asset is skipped; the others still count
            }
          }(),
      ]);
      for (var j = 0; j < batch.length; j++) {
        results[batch[j].index] = loaded[j];
      }
    }
    return results;
  }

  void _openVideo(String id, {String? playlistId}) =>
      _s.nav.go(VideoRoute(id, playlistId: playlistId));

  void _openPlaylist(String playlistId) {
    setState(() {
      _openPlaylistId = playlistId;
      _line = null;
    });
  }

  void _open() {
    final text = _link.text;
    final video = youTubeVideoId(text);
    final list = youTubePlaylistId(text);
    if (video != null) {
      clearPlaylistNavReturn(_s.nav);
      _openVideo(video, playlistId: list);
      return;
    }
    if (list != null) {
      final p = playlistFor(
        list,
        all: _all,
        enablePending: widget.enablePending,
      );
      _link.clear();
      _openPlaylist(p?.youTubePlaylistId ?? p?.id ?? list);
      return;
    }
    setState(() => _line = VideoWording.badLink);
  }

  Future<void> _remove(SavedItem i) async {
    final next = await _shelf.remove(i.kind, i.id);
    if (!mounted) return;
    setState(() => _saved = next);
  }

  @override
  Widget build(BuildContext context) {
    final openPlaylistId = _openPlaylistId;
    if (openPlaylistId != null) {
      return PlaylistScreen(
        services: _s,
        playlistId: openPlaylistId,
        playlists: widget.playlists,
        enablePending: widget.enablePending,
        personalUseTranscripts: widget.personalUseTranscripts,
        openExternalUrl: widget.openExternalUrl ?? _s.openExternalUrl,
        onBack: () {
          clearPlaylistNavReturn(_s.nav);
          setState(() {
            _openPlaylistId = null;
            _saved = _shelf.read();
          });
        },
        onOpenVideo: (videoId, canonicalPlaylistId) {
          markPlaylistNavReturn(
            _s.nav,
            playlistId: canonicalPlaylistId,
            openedFromHub: true,
          );
          _openVideo(videoId, playlistId: canonicalPlaylistId);
        },
      );
    }
    final ranked = rankFeed([
      for (final p in _enabled)
        FeedEntry(playlist: p, knownPercent: _percents[p.id]),
    ], learnerCefrLevel(_s.progress.levelResult));
    return Material(
      color: NocheColors.ground,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              key: const Key('videos-list'),
              padding: const EdgeInsetsDirectional.only(bottom: 24),
              children: [
                _header(),
                _paste(),
                if (_saved.isNotEmpty) ...[
                  _section(
                    VideoWording.savedShelf,
                    key: const Key('videos-saved-section'),
                  ),
                  for (final i in _saved) _savedRow(i),
                ],
                _section(
                  VideoWording.suggested,
                  key: const Key('videos-suggested-section'),
                ),
                if (ranked.isEmpty)
                  _plain(VideoWording.noSuggestions)
                else
                  for (final e in ranked) _card(e),
                const SizedBox(height: 24),
                _legal(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() => SizedBox(
    height: 56,
    child: Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, end: 16),
      child: Row(
        children: [
          Pressable(
            key: const Key('videos-back'),
            disc: true,
            onPressed: _s.nav.back,
            semanticLabel: NocheA11y.label(
              NocheA11y.back,
              courseWords: _s.course.language.a11yWords,
            ),
            builder: (context, _) => const SizedBox(
              width: NocheSize.touch,
              height: NocheSize.touch,
              child: Center(
                child: NocheIcon(
                  NocheIcons.back,
                  size: 24,
                  strokeWidth: 2.2,
                  color: NocheColors.text,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            VideoWording.hubTitle,
            style: NocheType.pageTitle.copyWith(color: NocheColors.text),
          ),
        ],
      ),
    ),
  );

  Widget _plain(String line, {Key? key}) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
    child: Text(
      line,
      key: key,
      style: NocheType.bodySmall.copyWith(color: NocheColors.label),
    ),
  );

  Widget _section(String title, {Key? key}) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(16, 24, 16, 4),
    child: Text(
      title,
      key: key,
      style: NocheType.row.copyWith(color: NocheColors.text),
    ),
  );

  Widget _paste() {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(NocheSize.tileRadius),
      borderSide: const BorderSide(color: NocheColors.line),
    );
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('videos-link'),
            controller: _link,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            onSubmitted: (v) {
              if (v.trim().isNotEmpty) _open();
            },
            autocorrect: false,
            enableSuggestions: false,
            cursorColor: NocheColors.next,
            // A web link reads left to right in every course.
            textDirection: TextDirection.ltr,
            style: _field(NocheType.body, NocheColors.text),
            decoration: InputDecoration(
              filled: true,
              fillColor: NocheColors.panel,
              labelText: VideoWording.pasteLabel,
              labelStyle: _field(NocheType.body, NocheColors.label),
              floatingLabelStyle: _field(NocheType.label, NocheColors.text),
              hintText: VideoWording.pasteHint,
              hintStyle: _field(NocheType.body, NocheColors.label),
              contentPadding: const EdgeInsetsDirectional.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
              border: border,
              enabledBorder: border,
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(NocheSize.tileRadius),
                borderSide: const BorderSide(color: NocheColors.text),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _Pill(
            key: const Key('videos-open'),
            label: VideoWording.open,
            primary: true,
            onPressed: _linkHasText ? _open : null,
          ),
          if (_line != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 12),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _line!,
                  key: const Key('videos-line'),
                  style: NocheType.bodySmall.copyWith(color: NocheColors.label),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 10),
            child: Text(
              VideoWording.hubHint,
              key: const Key('videos-hint'),
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(FeedEntry e) {
    final p = e.playlist;
    final percent = e.knownPercent;
    final empty = p.items.isEmpty;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
      child: Pressable(
        key: Key('videos-card-${p.id}'),
        onPressed: () => _openPlaylist(p.youTubePlaylistId ?? p.id),
        semanticLabel: '${p.title}, ${p.creator}',
        builder: (context, _) => Container(
          padding: const EdgeInsetsDirectional.all(16),
          decoration: BoxDecoration(
            color: NocheColors.panel,
            border: Border.all(color: NocheColors.line),
            borderRadius: BorderRadius.circular(NocheSize.tileRadius),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!empty) ...[
                YouTubeThumbnail(
                  videoId: p.items.first.videoId,
                  width: 80,
                  height: 45,
                  borderRadius: 8,
                  imageKey: Key('videos-card-thumb-${p.id}'),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            p.title,
                            style: NocheType.row.copyWith(
                              color: NocheColors.text,
                            ),
                          ),
                        ),
                        if (percent != null)
                          Semantics(
                            label: VideoWording.percentKnownLabel(percent),
                            excludeSemantics: true,
                            child: Text(
                              VideoWording.percentKnown(percent),
                              key: Key('videos-badge-${p.id}'),
                              style: NocheType.labelStrong.copyWith(
                                color: NocheColors.listening,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      p.creator,
                      style: NocheType.bodySmall.copyWith(
                        color: NocheColors.label,
                      ),
                    ),
                    Text(
                      VideoWording.levelAccent(p.cefrLevel, p.accent),
                      style: NocheType.bodySmall.copyWith(
                        color: NocheColors.label,
                      ),
                    ),
                    Text(
                      p.attribution,
                      style: NocheType.bodySmall.copyWith(
                        color: NocheColors.label,
                      ),
                    ),
                    if (empty) ...[
                      const SizedBox(height: 4),
                      Text(
                        VideoWording.noVideosYet,
                        key: Key('videos-empty-${p.id}'),
                        style: NocheType.bodySmall.copyWith(
                          color: NocheColors.label,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _savedRow(SavedItem i) {
    final video = i.kind == SavedKind.video;
    final knownVideo = video
        ? videoFor(i.id, all: _all, enablePending: widget.enablePending)
        : null;
    final p = video
        ? null
        : playlistFor(i.id, all: _all, enablePending: widget.enablePending);
    final knownTitle = (video ? knownVideo?.title : p?.title)?.trim();
    final label = knownTitle != null && knownTitle.isNotEmpty
        ? knownTitle
        : '${video ? VideoWording.savedVideo : VideoWording.savedPlaylist} · ${i.id}';
    final placeIndex = p != null && p.items.isNotEmpty
        ? _places.indexFor(p)
        : -1;
    final placeText = placeIndex >= 0
        ? VideoWording.position(placeIndex, p!.items.length)
        : null;
    final thumbId = video
        ? i.id
        : (p != null && p.items.isNotEmpty ? p.items.first.videoId : null);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 4, 0),
      child: Row(
        children: [
          Expanded(
            child: Pressable(
              key: Key('videos-saved-${i.kind.name}-${i.id}'),
              onPressed: video
                  ? () {
                      clearPlaylistNavReturn(_s.nav);
                      _openVideo(i.id);
                    }
                  : () => _openPlaylist(p?.youTubePlaylistId ?? p?.id ?? i.id),
              semanticLabel: placeText != null ? '$label, $placeText' : label,
              builder: (context, _) => ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 60),
                child: Padding(
                  padding: const EdgeInsetsDirectional.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      YouTubeThumbnail(
                        videoId: thumbId,
                        width: 80,
                        height: 45,
                        borderRadius: 8,
                        imageKey: Key('videos-saved-thumb-${i.id}'),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NocheType.body.copyWith(
                                color: NocheColors.text,
                              ),
                            ),
                            if (placeText != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                placeText,
                                style: NocheType.bodySmall.copyWith(
                                  color: NocheColors.label,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Pressable(
            key: Key('videos-remove-${i.kind.name}-${i.id}'),
            onPressed: () => unawaited(_remove(i)),
            semanticLabel: VideoWording.remove,
            builder: (context, _) => SizedBox(
              height: NocheSize.touch,
              child: Center(
                child: Padding(
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 12,
                  ),
                  child: Text(
                    VideoWording.remove,
                    style: NocheType.body.copyWith(color: NocheColors.label),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _legal() => Padding(
    padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
    child: Column(
      key: const Key('videos-legal'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final line in const [
          VideoWording.youTubeTerms,
          VideoWording.googlePrivacy,
        ])
          Text(
            line,
            style: NocheType.bodySmall.copyWith(color: NocheColors.label),
          ),
      ],
    ),
  );
}

/// A field's text style; the field needs a text baseline.
TextStyle _field(TextStyle base, Color color) =>
    base.copyWith(color: color, textBaseline: TextBaseline.alphabetic);

/// A pill button: orange when primary, panel otherwise; grey when off.
class _Pill extends StatelessWidget {
  const _Pill({
    super.key,
    required this.label,
    required this.onPressed,
    this.primary = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final on = onPressed != null;
    return Pressable(
      onPressed: onPressed,
      semanticLabel: label,
      builder: (context, _) => Container(
        height: math.max(NocheSize.touch, 48),
        alignment: AlignmentDirectional.center,
        decoration: BoxDecoration(
          color: primary && on ? NocheColors.next : NocheColors.panel,
          border: Border.all(color: NocheColors.line),
          borderRadius: BorderRadius.circular(NocheSize.touch / 2),
        ),
        child: Text(
          label,
          style: NocheType.button.copyWith(
            color: !on
                ? NocheColors.label
                : primary
                ? NocheColors.onAccent
                : NocheColors.text,
          ),
        ),
      ),
    );
  }
}
