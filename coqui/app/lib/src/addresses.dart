/// The app's addresses: every screen has a stable one, after the `#` (GitHub Pages has no fallback for path
/// addresses, so the app uses hash addresses).
///
/// | Screen                         | Address                             | Route                                |
/// | ------------------------------ | ----------------------------------- | ------------------------------------ |
/// | the Town (home)                | `#/town`                            | `TabRoute('town')`                   |
/// | a tab                          | `#/tab/<id>`                        | `TabRoute(id)`                       |
/// | a story                        | `#/cuento/<id>`                     | `StoryRoute(id)`                     |
/// | a story told straight through  | `#/cuento/<id>?oir=1`               | `StoryRoute(id, listen: true)`       |
/// | Repaso                         | `#/repaso`                          | `ReviewRoute()`                      |
/// | Repaso, practice               | `#/repaso?practica=1`               | `ReviewRoute(practice: true)`        |
/// | the level check                | `#/nivel`                           | `LevelCheckRoute()`                  |
/// | a book                         | `#/libro/<id>`                      | `BookRoute(id)`                      |
/// | the call for a place           | `#/llamada/<placeId>`               | `CallRoute(placeId)`                 |
/// | a specific call for a place    | `#/llamada/<placeId>?call=<callId>` | `CallRoute(placeId, callId: callId)` |
/// | the voice test                 | `#/prueba-voz`                      | `VoiceTestRoute()`                   |
/// | the language picker            | `#/idiomas`                         | `LanguagesRoute()`                   |
/// | the subscription plans         | `#/planes`                          | `PlansRoute()`                       |
/// | adding own books/texts         | `#/importar`                        | `ImportRoute()`                      |
/// | adding a word or a goal        | `#/agregar`                         | `AddWordRoute()`                     |
/// | one place on the map           | `#/lugar/<placeId>`                 | `PlaceRoute(placeId)`                |
/// | the videos hub                 | `#/videos`                          | `VideosRoute()`                      |
/// | a YouTube playlist             | `#/playlist/<playlistId>`           | `PlaylistRoute(playlistId)`          |
/// | a YouTube video                | `#/video/<videoId>`                 | `VideoRoute(videoId)`                |
/// | a video, from a playlist       | `#/video/<videoId>?list=<listId>`   | `VideoRoute(videoId, playlistId: listId)` |
///
/// The Town is home: anything that names no route opens it. `#/town?pack=es|fr|ar` is the Town too (the host applies
/// the language once). The tab bar's ids are `library`, `words`, `map`, `speak`, `me`; `map` is its centre, which is
/// home, so `#/tab/map` is not a screen of its own: it is the Town's address by another name. `#/tab/town` names
/// nothing. Story, book and place ids are the course's (lower-case
/// letters, digits and hyphens). Call ids also allow underscores (`[a-z0-9][a-z0-9_-]*`). Video ids are YouTube's 11-character ids
/// (`isYouTubeVideoId`); playlist ids pass `isYouTubePlaylistId`, and only one `list=` is allowed. Anything else is
/// not an address of the app.
library;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart' show NocheTabs;

/// The five tab ids, in the tab bar's order.
const List<String> tabIds = NocheTabs.order;

/// The Town's tab id: where the app starts, and where an unknown address goes. The tab bar shows it as its centre
/// ([NocheTabs.map]).
const String homeTab = 'town';

/// Home.
const AppRoute homeRoute = TabRoute(homeTab);

/// Home's address (`#/town`, with optional `?pack=es|fr|ar`).
const String townPath = '/town';

/// The go_router path of every address above, one per route kind.
const List<String> addressPatterns = [
  townPath,
  '/tab/:id',
  '/cuento/:id',
  '/repaso',
  '/nivel',
  '/examen/:id',
  '/libro/:id',
  '/llamada/:id',
  '/prueba-voz',
  '/idiomas',
  '/planes',
  '/importar',
  '/agregar',
  '/lugar/:id',
  '/video/:id',
  '/videos',
  '/playlist/:id',
];

final RegExp _id = RegExp(r'^[a-z0-9][a-z0-9-]*$');
final RegExp _callId = RegExp(r'^[a-z0-9][a-z0-9_-]*$');

/// The address of [route] (the part after `#`).
String addressOf(AppRoute route) => switch (route) {
  TabRoute(tab: homeTab || NocheTabs.map) => townPath,
  TabRoute(:final tab) => '/tab/$tab',
  StoryRoute(:final id, :final listen) =>
    '/cuento/$id${listen ? '?oir=1' : ''}',
  ReviewRoute(:final practice) => '/repaso${practice ? '?practica=1' : ''}',
  LevelCheckRoute() => '/nivel',
  StageExamRoute(:final stage) => '/examen/${stage.name}',
  BookRoute(:final id) => '/libro/$id',
  CallRoute(:final placeId, :final callId) =>
    callId == null
        ? '/llamada/$placeId'
        : '/llamada/$placeId?call=${Uri.encodeQueryComponent(callId)}',
  VoiceTestRoute() => '/prueba-voz',
  LanguagesRoute() => '/idiomas',
  PlansRoute() => '/planes',
  ImportRoute() => '/importar',
  AddWordRoute() => '/agregar',
  PlaceRoute(:final placeId) => '/lugar/$placeId',
  VideosRoute() => '/videos',
  PlaylistRoute(:final playlistId) => '/playlist/$playlistId',
  VideoRoute(:final videoId, :final playlistId) =>
    playlistId == null
        ? '/video/$videoId'
        : '/video/$videoId?list=${Uri.encodeQueryComponent(playlistId)}',
};

/// The route an address names, or null when it names none.
AppRoute? routeOf(Uri address) {
  final s = address.pathSegments.where((p) => p.isNotEmpty).toList();
  final q = address.queryParameters;
  if (s.length == 2) {
    final id = s[1];
    switch (s[0]) {
      case 'tab':
        if (id == NocheTabs.map) return homeRoute;
        return tabIds.contains(id) ? TabRoute(id) : null;
      case 'cuento':
        return _id.hasMatch(id)
            ? StoryRoute(id, listen: q['oir'] == '1')
            : null;
      case 'libro':
        return _id.hasMatch(id) ? BookRoute(id) : null;
      case 'llamada':
        if (!_id.hasMatch(id)) return null;
        final calls = address.queryParametersAll['call'];
        if (calls == null || calls.isEmpty) return CallRoute(id);
        if (calls.length != 1) return null;
        final callId = calls.single;
        return _callId.hasMatch(callId) ? CallRoute(id, callId: callId) : null;
      case 'lugar':
        return _id.hasMatch(id) ? PlaceRoute(id) : null;
      case 'examen':
        final stage = CheckLevel.fromStageSlug(id);
        return stage == null ? null : StageExamRoute(stage);
      case 'video':
        if (!isYouTubeVideoId(id)) return null;
        final lists = address.queryParametersAll['list'];
        if (lists == null || lists.isEmpty) return VideoRoute(id);
        if (lists.length != 1) return null;
        final listId = lists.single;
        return isYouTubePlaylistId(listId)
            ? VideoRoute(id, playlistId: listId)
            : null;
      case 'playlist':
        return isYouTubePlaylistId(id) ? PlaylistRoute(id) : null;
    }
    return null;
  }
  if (s.length == 1) {
    switch (s[0]) {
      case 'repaso':
        return ReviewRoute(practice: q['practica'] == '1');
      case 'nivel':
        return const LevelCheckRoute();
      case 'prueba-voz':
        return const VoiceTestRoute();
      case 'idiomas':
        return const LanguagesRoute();
      case 'planes':
        return const PlansRoute();
      case 'importar':
        return const ImportRoute();
      case 'agregar':
        return const AddWordRoute();
      case 'videos':
        return const VideosRoute();
      case 'town':
        return homeRoute;
    }
  }
  return null;
}
