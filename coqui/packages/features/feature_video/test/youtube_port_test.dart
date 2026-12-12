import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:feature_video/src/player.dart';
import 'package:feature_video/src/youtube_port.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

class _Controller extends Fake implements YoutubePlayerController {
  final events = StreamController<YoutubePlayerValue>.broadcast(sync: true);
  final calls = <String>[];

  @override
  Stream<YoutubePlayerValue> get stream => events.stream;

  void report(PlayerState state) =>
      events.add(YoutubePlayerValue(playerState: state));

  @override
  Future<void> playVideo() async => calls.add('play');

  @override
  Future<void> pauseVideo() async => calls.add('pause');

  @override
  Future<void> loadVideoById({
    required String videoId,
    double? startSeconds,
    double? endSeconds,
  }) async => calls.add('load $videoId');

  @override
  Future<void> close() => events.close();
}

Directory _packageRoot() {
  final cwd = Directory.current;
  if (File('${cwd.path}/pubspec.yaml').existsSync() &&
      Directory('${cwd.path}/assets').existsSync()) {
    return cwd;
  }
  final fromCoqui = Directory('${cwd.path}/packages/features/feature_video');
  if (File('${fromCoqui.path}/pubspec.yaml').existsSync()) {
    return fromCoqui;
  }
  throw StateError('Could not locate feature_video root from ${cwd.path}');
}

Map<String, dynamic> runJsScenario(Map<String, dynamic> scenario) {
  final jsPath = '${_packageRoot().path}/assets/youtube_player.js';
  const nodeRunner = r'''
const fs = require('fs');
const vm = require('vm');

const scenario = JSON.parse(process.argv[1]);
const scriptSource = fs.readFileSync(process.argv[2], 'utf8');

const parentMessages = [];
const replyMessages = [];
const appendedScripts = [];
const playerCalls = [];
const createdPlayers = [];
const listeners = {};
const clearedIntervals = [];
let nextTimerId = 1;
const activeIntervals = new Map();
let lastPlayerEvents = null;

const rootAttrs = {};
const mountEl = { id: 'player-mount' };
let lastScriptNode = null;
const headEl = {
  appendChild(node) {
    lastScriptNode = node;
    appendedScripts.push({ src: node.src, async: !!node.async });
  }
};

const documentObj = {
  documentElement: {
    setAttribute(name, value) {
      rootAttrs[name] = value;
    },
    getAttribute(name) {
      return rootAttrs[name];
    },
    appendChild(node) {
      lastScriptNode = node;
      appendedScripts.push({ src: node.src, async: !!node.async });
    }
  },
  head: headEl,
  getElementById(id) {
    return id === mountEl.id ? mountEl : null;
  },
  createElement(tag) {
    return { tagName: tag.toUpperCase(), src: '', async: false };
  }
};

const parentObj = {
  postMessage(msg, targetOrigin) {
    parentMessages.push({ msg, targetOrigin });
  }
};

const otherWindow = {
  postMessage(msg, targetOrigin) {
    replyMessages.push({ source: 'other', msg, targetOrigin });
  }
};

function MockPlayer(elId, config) {
  createdPlayers.push({ elId, host: config.host, playerVars: config.playerVars });
  lastPlayerEvents = config.events || {};
  this.playVideo = () => { playerCalls.push(['playVideo']); };
  this.pauseVideo = () => { playerCalls.push(['pauseVideo']); };
  this.seekTo = (s, ahead) => { playerCalls.push(['seekTo', s, ahead]); };
  this.setPlaybackRate = (r) => { playerCalls.push(['setPlaybackRate', r]); };
  this.loadVideoById = (opts) => { playerCalls.push(['loadVideoById', opts]); };
  this.getCurrentTime = () => 42.25;
  this.getVideoLoadedFraction = () => 0.75;
  this.getVideoData = () => ({ video_id: 'abc12345678', title: 'Test', author: 'Coqui' });
  this.getPlaylist = () => ['abc12345678'];
  this.getAvailablePlaybackRates = () => [0.5, 1, 1.5];
}

const windowObj = {
  location: {
    search: scenario.search || '',
    origin: scenario.origin !== undefined ? scenario.origin : 'https://example.com'
  },
  parent: parentObj,
  document: documentObj,
  addEventListener(type, fn) {
    listeners[type] = listeners[type] || [];
    listeners[type].push(fn);
  },
  YT: scenario.preloadedYt ? { Player: MockPlayer } : undefined
};

const context = {
  window: windowObj,
  document: documentObj,
  URLSearchParams,
  Object,
  JSON,
  Error,
  String,
  Number,
  Math,
  Array,
  parseInt,
  isFinite,
  setInterval(fn, ms) {
    const id = nextTimerId++;
    activeIntervals.set(id, { fn, ms });
    return id;
  },
  clearInterval(id) {
    clearedIntervals.push(id);
    activeIntervals.delete(id);
  }
};

vm.runInNewContext(scriptSource, context);

if (scenario.triggerApiReady && typeof windowObj.onYouTubeIframeAPIReady === 'function') {
  windowObj.YT = { Player: MockPlayer };
  windowObj.onYouTubeIframeAPIReady();
}

if (scenario.triggerScriptError && lastScriptNode && typeof lastScriptNode.onerror === 'function') {
  lastScriptNode.onerror();
}

if (lastPlayerEvents && Array.isArray(scenario.emitEvents)) {
  for (const ev of scenario.emitEvents) {
    if (ev.type === 'tickIntervals') {
      for (const entry of activeIntervals.values()) {
        entry.fn();
      }
      continue;
    }
    if (ev.type === 'pagehide') {
      for (const fn of (listeners.pagehide || [])) {
        fn();
      }
      continue;
    }
    if (typeof lastPlayerEvents[ev.type] === 'function') {
      lastPlayerEvents[ev.type]({ data: ev.data });
    }
  }
}

if (Array.isArray(scenario.incomingMessages)) {
  for (const m of scenario.incomingMessages) {
    const src = m.fromParent === false ? otherWindow : parentObj;
    // Spy on reply target via wrapper on parentObj when expecting reply
    const event = {
      source: src,
      origin: m.origin,
      data: m.data
    };
    for (const fn of (listeners.message || [])) {
      fn(event);
    }
  }
}

process.stdout.write(JSON.stringify({
  mountId: mountEl.id,
  rootAttrs,
  appendedScripts,
  createdPlayers,
  parentMessages,
  replyMessages,
  playerCalls,
  listenerCount: {
    message: (listeners.message || []).length,
    pagehide: (listeners.pagehide || []).length
  },
  hasOnReadyHook: typeof windowObj.onYouTubeIframeAPIReady === 'function',
  activeIntervalCount: activeIntervals.size,
  clearedIntervals,
  intervalMs: Array.from(activeIntervals.values()).map((x) => x.ms)
}));
''';

  final result = Process.runSync('node', [
    '-e',
    nodeRunner,
    jsonEncode(scenario),
    jsPath,
  ]);
  if (result.exitCode != 0) {
    fail('Node runner failed (${result.exitCode}): ${result.stderr}');
  }
  return jsonDecode(result.stdout as String) as Map<String, dynamic>;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('initial YouTube cue', () {
    late _Controller controller;
    late YouTubePort port;

    setUp(() {
      controller = _Controller();
      port = YouTubePort.withController(controller);
      addTearDown(port.close);
    });

    test('early Play waits for the cue and starts only once', () async {
      await port.play();
      controller.report(PlayerState.unStarted);
      await port.play();
      expect(controller.calls, isEmpty);
      controller.report(PlayerState.cued);
      controller.report(PlayerState.cued);
      expect(controller.calls, ['play']);
      controller.report(PlayerState.playing);
      await port.pause();
      controller.report(PlayerState.paused);
      await port.play();
      expect(controller.calls, ['play', 'pause', 'play']);
    });

    test(
      'a cue alone never starts playback and a later tap plays immediately',
      () async {
        controller.report(PlayerState.cued);
        expect(controller.calls, isEmpty);
        await port.play();
        expect(controller.calls, ['play']);
      },
    );

    test('pause cancels an early tap', () async {
      await port.play();
      await port.pause();
      controller.report(PlayerState.cued);
      expect(controller.calls, isEmpty);
    });

    test('a failed cue clears a pending play', () async {
      await port.play();
      controller.events.add(
        YoutubePlayerValue(error: YoutubeError.notEmbeddable),
      );
      controller.report(PlayerState.cued);
      expect(controller.calls, isEmpty);
    });

    test('playing in the embed supersedes a pending tap', () async {
      await port.play();
      controller.report(PlayerState.playing);
      controller.report(PlayerState.paused);
      controller.report(PlayerState.cued);
      expect(controller.calls, isEmpty);
    });

    test('an early tap does not follow a playlist change', () async {
      await port.play();
      await port.loadVideo('abcdefghijk');
      controller.report(PlayerState.cued);
      expect(controller.calls, ['load abcdefghijk']);
    });
  });

  group('buildYoutubePlayerParams', () {
    test('defaults to privacy-enhanced host and sets explicit origin', () {
      final params = buildYoutubePlayerParams(captionLanguage: 'es');
      final map = params.toMap();

      expect(params.host, youtubeNoCookieHost);
      expect(params.origin, youtubeNoCookieHost);
      expect(map['origin'], youtubeNoCookieHost);
      expect(map['widget_referrer'], youtubeNoCookieHost);
      expect(map['cc_lang_pref'], 'es');
      expect(map['cc_load_policy'], 1);
      expect(map['controls'], 1);
    });

    test('uses standard youtube.com host and origin when privacyEnhancedMode is false', () {
      final params = buildYoutubePlayerParams(
        captionLanguage: 'es',
        privacyEnhancedMode: false,
      );
      final map = params.toMap();

      expect(params.host, youtubeStandardHost);
      expect(params.origin, youtubeStandardHost);
      expect(map['origin'], youtubeStandardHost);
      expect(map['widget_referrer'], youtubeStandardHost);
    });
  });

  group('buildWebPlayerHostUri and loadYoutubePlayer', () {
    test('resolves same-origin asset URI from root baseUri', () {
      final params = buildYoutubePlayerParams(captionLanguage: 'es');
      final uri = buildWebPlayerHostUri(
        params: params,
        playerId: 'youtube_dQw4w9WgXcQ',
        baseUri: Uri.parse('https://example.com/#/video/dQw4w9WgXcQ'),
      );

      expect(
        uri.toString().split('?').first,
        'https://example.com/assets/packages/feature_video/assets/youtube_player.html',
      );
      expect(uri.queryParameters['playerId'], 'youtube_dQw4w9WgXcQ');
      expect(uri.queryParameters['host'], youtubeNoCookieHost);
      expect(uri.queryParameters['pointerEvents'], 'initial');
      expect(uri.queryParameters['videoStateUpdateInterval'], '100');

      final vars = jsonDecode(
        uri.queryParameters['playerVars']!,
      ) as Map<String, dynamic>;
      expect(vars['origin'], 'https://example.com');
      expect(vars['widget_referrer'], 'https://example.com');
      expect(vars['cc_lang_pref'], 'es');
    });

    test('resolves same-origin asset URI from subpath baseUri', () {
      final params = buildYoutubePlayerParams(
        captionLanguage: 'es',
        privacyEnhancedMode: false,
      );
      final uri = buildWebPlayerHostUri(
        params: params,
        playerId: 'youtube_abc12345678',
        baseUri: Uri.parse(
          'https://salimocasio-dev.github.io/field-notes/app/#/video/dQw4w9WgXcQ',
        ),
      );

      expect(
        uri.toString().split('?').first,
        'https://salimocasio-dev.github.io/field-notes/app/assets/packages/feature_video/assets/youtube_player.html',
      );
      expect(uri.queryParameters['host'], youtubeStandardHost);
      final vars = jsonDecode(
        uri.queryParameters['playerVars']!,
      ) as Map<String, dynamic>;
      expect(vars['origin'], 'https://salimocasio-dev.github.io');
      expect(vars['widget_referrer'], 'https://salimocasio-dev.github.io');
    });

    test('rejects invalid playerId and non-http(s) baseUri', () {
      final params = buildYoutubePlayerParams(captionLanguage: 'es');
      for (final badId in ['', 'bad id', '"><script>alert(1)</script>']) {
        expect(
          () => buildWebPlayerHostUri(
            params: params,
            playerId: badId,
            baseUri: Uri.parse('https://example.com/'),
          ),
          throwsArgumentError,
          reason: 'Expected ArgumentError for playerId=$badId',
        );
      }

      for (final badUri in [
        Uri.parse('file:///tmp/index.html'),
        Uri.parse('javascript:alert(1)'),
        Uri.parse('data:text/html,hi'),
      ]) {
        expect(
          () => buildWebPlayerHostUri(
            params: params,
            playerId: 'player',
            baseUri: badUri,
          ),
          throwsArgumentError,
          reason: 'Expected ArgumentError for baseUri=$badUri',
        );
      }
    });

    test('loadYoutubePlayer routes web to loadRequest and mobile to loadHtmlFallback', () async {
      final params = buildYoutubePlayerParams(captionLanguage: 'es');
      Uri? requestedUri;
      var fallbackCalled = false;

      await loadYoutubePlayer(
        params: params,
        id: 'youtube_dQw4w9WgXcQ',
        baseUrl: youtubeNoCookieHost,
        isWeb: true,
        baseUri: Uri.parse('https://example.com/#/video/dQw4w9WgXcQ'),
        loadRequest: (uri) async {
          requestedUri = uri;
        },
        loadHtmlFallback: (p, {baseUrl, required id}) async {
          fallbackCalled = true;
        },
      );

      expect(requestedUri, isNotNull);
      expect(
        requestedUri!.path,
        '/assets/packages/feature_video/assets/youtube_player.html',
      );
      expect(fallbackCalled, isFalse);

      requestedUri = null;
      YoutubePlayerParams? fallbackParams;
      String? fallbackBaseUrl;
      String? fallbackId;

      await loadYoutubePlayer(
        params: params,
        id: 'youtube_dQw4w9WgXcQ',
        baseUrl: youtubeNoCookieHost,
        isWeb: false,
        loadRequest: (uri) async {
          requestedUri = uri;
        },
        loadHtmlFallback: (p, {baseUrl, required id}) async {
          fallbackCalled = true;
          fallbackParams = p;
          fallbackBaseUrl = baseUrl;
          fallbackId = id;
        },
      );

      expect(requestedUri, isNull);
      expect(fallbackCalled, isTrue);
      expect(fallbackParams, same(params));
      expect(fallbackBaseUrl, youtubeNoCookieHost);
      expect(fallbackId, 'youtube_dQw4w9WgXcQ');
    });
  });

  group('bundled web host assets', () {
    test('assets exist on disk, are declared in pubspec.yaml, and load via rootBundle', () async {
      final root = _packageRoot();
      final pubspec = File('${root.path}/pubspec.yaml').readAsStringSync();

      for (final name in [
        'youtube_player.html',
        'youtube_player.js',
        'youtube_player.css',
      ]) {
        expect(
          File('${root.path}/assets/$name').existsSync(),
          isTrue,
          reason: 'assets/$name must exist on disk',
        );
        expect(
          pubspec.contains('assets/$name'),
          isTrue,
          reason: 'pubspec.yaml must declare assets/$name',
        );
        final bundled = await rootBundle.loadString(
          'packages/feature_video/assets/$name',
        );
        expect(bundled.trim(), isNotEmpty);
      }
    });

    test('youtube_player.html carries strict CSP with zero inline scripts, styles, or handlers', () {
      final html = File('${_packageRoot().path}/assets/youtube_player.html')
          .readAsStringSync();

      final cspMatch = RegExp(
        r'''<meta[^>]*http-equiv=["']Content-Security-Policy["'][^>]*content="([^"]+)"''',
        caseSensitive: false,
      ).firstMatch(html);
      expect(cspMatch, isNotNull);
      final csp = cspMatch!.group(1)!;
      expect(csp, contains("default-src 'none'"));
      expect(csp, contains("object-src 'none'"));
      expect(csp, contains("base-uri 'self'"));
      expect(csp, contains("'self'"));
      expect(csp, contains('https://www.youtube.com'));
      expect(csp, contains('https://s.ytimg.com'));
      expect(csp, contains('https://www.youtube-nocookie.com'));
      expect(csp, isNot(contains('unsafe-inline')));
      expect(csp, isNot(contains('unsafe-eval')));

      final scriptMatches = RegExp(
        r'<script([^>]*)>([\s\S]*?)</script>',
        caseSensitive: false,
      ).allMatches(html);
      expect(scriptMatches, isNotEmpty);
      for (final match in scriptMatches) {
        final attrs = match.group(1) ?? '';
        final body = match.group(2) ?? '';
        expect(attrs, contains('src='));
        expect(body.trim(), isEmpty);
      }

      expect(RegExp(r'<style\b', caseSensitive: false).hasMatch(html), isFalse);
      expect(
        RegExp(r'\bon[a-z]+\s*=', caseSensitive: false).hasMatch(html),
        isFalse,
      );
    });

    test(
      'youtube_player.js avoids dangerous sinks and wildcard postMessage',
      () {
        final js = File('${_packageRoot().path}/assets/youtube_player.js')
            .readAsStringSync();

        expect(js, isNot(contains('eval(')));
        expect(js, isNot(contains('new Function')));
        expect(js, isNot(contains('innerHTML')));
        expect(js, isNot(contains('outerHTML')));
        expect(js, isNot(contains('document.write')));
        expect(
          RegExp(r'''postMessage\([^)]*['"]\*['"]''').hasMatch(js),
          isFalse,
        );
      },
    );
  });

  group('youtube_player.js runtime behavior in Node', () {
    test('initializes player, applies attributes, enforces origin, and emits events', () {
      for (final host in [youtubeNoCookieHost, youtubeStandardHost]) {
        final res = runJsScenario({
          'search':
              '?playerId=youtube_dQw4w9WgXcQ&host=${Uri.encodeQueryComponent(host)}&pointerEvents=auto&videoStateUpdateInterval=250&playerVars=${Uri.encodeQueryComponent(jsonEncode({
                'cc_lang_pref': 'es',
                'controls': 1,
                'origin': 'https://evil.example',
                'evilKey': 'drop-me',
                'nested': {'a': 1},
              }))}',
          'origin': 'https://salimocasio-dev.github.io',
          'triggerApiReady': true,
          'emitEvents': [
            {'type': 'onReady'},
            {'type': 'onStateChange', 'data': 1},
            {'type': 'tickIntervals'},
            {'type': 'onPlaybackRateChange', 'data': 1.25},
            {'type': 'onStateChange', 'data': 2},
            {'type': 'onError', 'data': 153},
          ],
        });

        expect(res['mountId'], 'youtube_dQw4w9WgXcQ');
        expect(res['rootAttrs']['data-pointer-events'], 'auto');
        expect(res['appendedScripts'], [
          {'src': 'https://www.youtube.com/iframe_api', 'async': true},
        ]);

        final players = res['createdPlayers'] as List<dynamic>;
        expect(players, hasLength(1));
        final p = players.first as Map<String, dynamic>;
        expect(p['elId'], 'youtube_dQw4w9WgXcQ');
        expect(p['host'], host);

        final vars = p['playerVars'] as Map<String, dynamic>;
        expect(vars['cc_lang_pref'], 'es');
        expect(vars['controls'], 1);
        expect(vars['enablejsapi'], 1);
        expect(vars['origin'], 'https://salimocasio-dev.github.io');
        expect(vars['widget_referrer'], 'https://salimocasio-dev.github.io');
        expect(vars.containsKey('evilKey'), isFalse);
        expect(vars.containsKey('nested'), isFalse);

        final msgs = (res['parentMessages'] as List<dynamic>)
            .cast<Map<String, dynamic>>();
        expect(
          msgs.every(
            (m) => m['targetOrigin'] == 'https://salimocasio-dev.github.io',
          ),
          isTrue,
        );

        final payloads = msgs
            .map((m) => jsonDecode(m['msg'] as String) as Map<String, dynamic>)
            .toList();
        expect(payloads[0], {'playerId': 'youtube_dQw4w9WgXcQ', 'Ready': true});
        expect(payloads[1], {
          'playerId': 'youtube_dQw4w9WgXcQ',
          'StateChange': 1,
        });
        expect(payloads[2]['playerId'], 'youtube_dQw4w9WgXcQ');
        expect(jsonDecode(payloads[2]['VideoState'] as String), {
          'currentTime': 42.25,
          'loadedFraction': 0.75,
        });
        expect(payloads[3], {
          'playerId': 'youtube_dQw4w9WgXcQ',
          'PlaybackRateChange': 1.25,
        });
        expect(payloads[4], {
          'playerId': 'youtube_dQw4w9WgXcQ',
          'StateChange': 2,
        });
        expect(payloads[5], {
          'playerId': 'youtube_dQw4w9WgXcQ',
          'PlayerError': 153,
        });
        expect(res['activeIntervalCount'], 0);
      }
    });

    test('aborts on invalid playerId or invalid host without mutating DOM or loading API', () {
      final invalidSearches = [
        '?playerId=%22%3E%3Cscript%3Ealert(1)%3C%2Fscript%3E',
        '?playerId=..%2Fbad',
        '?playerId=ok&host=https%3A%2F%2Fevil.example',
        '?playerId=ok&host=javascript%3Aalert(1)',
        '?playerId=ok&host=http%3A%2F%2Fwww.youtube.com',
      ];

      for (final search in invalidSearches) {
        final res = runJsScenario({'search': search, 'triggerApiReady': true});
        expect(res['mountId'], 'player-mount', reason: search);
        expect(res['rootAttrs'], isEmpty, reason: search);
        expect(res['appendedScripts'], isEmpty, reason: search);
        expect(res['createdPlayers'], isEmpty, reason: search);
        expect(res['hasOnReadyHook'], isFalse, reason: search);
        expect(res['listenerCount']['message'], 0, reason: search);
      }
    });

    test('handles postMessage bridge calls and rejects unauthorized/disallowed calls', () {
      final res = runJsScenario({
        'search': '?playerId=youtube_dQw4w9WgXcQ',
        'origin': 'https://example.com',
        'preloadedYt': true,
        'incomingMessages': [
          {
            'origin': 'https://example.com',
            'data': jsonEncode({
              'key': 'null',
              'function': 'player.playVideo();',
            }),
          },
          {
            'origin': 'https://example.com',
            'data': jsonEncode({
              'key': 'null',
              'function': 'player.pauseVideo();',
            }),
          },
          {
            'origin': 'https://example.com',
            'data': jsonEncode({
              'key': 'null',
              'function': 'player.seekTo(37.5, true)',
            }),
          },
          {
            'origin': 'https://example.com',
            'data': jsonEncode({
              'key': 'null',
              'function': 'player.setPlaybackRate(1.25)',
            }),
          },
          {
            'origin': 'https://example.com',
            'data': jsonEncode({
              'key': 'null',
              'function': 'player.loadVideoById({<<quote>>videoId<<quote>>:<<quote>>abc12345678<<quote>>});',
            }),
          },
          {
            'origin': 'https://example.com',
            'data': jsonEncode({
              'key': '1001',
              'function': 'player.getCurrentTime();',
            }),
          },
          {
            'origin': 'https://example.com',
            'data': jsonEncode({'key': '1002', 'function': 'getVideoData()'}),
          },
          // Cross-origin: ignored completely
          {
            'origin': 'https://evil.example',
            'data': jsonEncode({
              'key': '1003',
              'function': 'player.playVideo();',
            }),
          },
          // Non-parent source: ignored completely
          {
            'fromParent': false,
            'origin': 'https://example.com',
            'data': jsonEncode({
              'key': '1004',
              'function': 'player.playVideo();',
            }),
          },
          // Disallowed methods: ignored/rejected; key gets empty reply so Dart doesn't hang
          {
            'origin': 'https://example.com',
            'data': jsonEncode({
              'key': '1005',
              'function': 'player.constructor();',
            }),
          },
          {
            'origin': 'https://example.com',
            'data': jsonEncode({
              'key': '1006',
              'function': 'eval(<<quote>>1<<quote>>)',
            }),
          },
        ],
      });

      expect(res['playerCalls'], [
        ['playVideo'],
        ['pauseVideo'],
        ['seekTo', 37.5, true],
        ['setPlaybackRate', 1.25],
        [
          'loadVideoById',
          {'videoId': 'abc12345678'},
        ],
      ]);

      final msgs = (res['parentMessages'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      // Only keys 1001, 1002, 1005, 1006 should have replied ("null" key and ignored origins/sources do not reply).
      expect(msgs, hasLength(4));
      expect(
        msgs.every((m) => m['targetOrigin'] == 'https://example.com'),
        isTrue,
      );

      final r0 = jsonDecode(msgs[0]['msg'] as String) as Map<String, dynamic>;
      final r1 = jsonDecode(msgs[1]['msg'] as String) as Map<String, dynamic>;
      final r2 = jsonDecode(msgs[2]['msg'] as String) as Map<String, dynamic>;
      final r3 = jsonDecode(msgs[3]['msg'] as String) as Map<String, dynamic>;

      expect(r0, {'1001': 42.25});
      expect(jsonDecode(r1['1002'] as String), {
        'video_id': 'abc12345678',
        'title': 'Test',
        'author': 'Coqui',
      });
      expect(r2, {'1005': ''});
      expect(r3, {'1006': ''});
    });

    test('tag.onerror posts PlayerError -1 to parent', () {
      final res = runJsScenario({
        'search': '?playerId=youtube_dQw4w9WgXcQ',
        'origin': 'https://example.com',
        'triggerScriptError': true,
      });

      final msgs = (res['parentMessages'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(msgs, hasLength(1));
      expect(msgs.first['targetOrigin'], 'https://example.com');
      expect(jsonDecode(msgs.first['msg'] as String), {
        'playerId': 'youtube_dQw4w9WgXcQ',
        'PlayerError': -1,
      });
    });
  });

  group('mapYoutubePlayerValue', () {
    test('maps YoutubePlayerValue error to VideoPlayState.failed', () {
      final failed = mapYoutubePlayerValue(
        YoutubePlayerValue(
          playerState: PlayerState.unStarted,
          error: YoutubeError.notEmbeddable,
          playbackRate: 1.25,
        ),
      );
      expect(failed.state, VideoPlayState.failed);
      expect(failed.rate, 1.25);

      final unknownErr = mapYoutubePlayerValue(
        YoutubePlayerValue(error: YoutubeError.fromCode(-1)),
      );
      expect(unknownErr.state, VideoPlayState.failed);
    });
  });

  group('isFatalWebResourceError', () {
    test(
      'treats subresource errors as non-fatal and main-frame or null as fatal',
      () {
        expect(
          isFatalWebResourceError(
            const YoutubeWebResourceError(
              errorCode: -1,
              description: 'subresource blocked',
              isForMainFrame: false,
            ),
          ),
          isFalse,
        );
        expect(
          isFatalWebResourceError(
            const YoutubeWebResourceError(
              errorCode: -2,
              description: 'main frame failed',
              isForMainFrame: true,
            ),
          ),
          isTrue,
        );
        expect(
          isFatalWebResourceError(
            const YoutubeWebResourceError(
              errorCode: -3,
              description: 'unknown frame error',
            ),
          ),
          isTrue,
        );
      },
    );
  });
}
