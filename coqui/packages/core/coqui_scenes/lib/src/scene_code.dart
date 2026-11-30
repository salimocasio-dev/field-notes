/// The scenes' code, by place: `sceneRegistry`, `loadPlaceScenes` and `placeScenesLoaded`. On the web each place library
/// is deferred (scene_code_web.dart); everywhere else all of them are linked in (scene_code_io.dart).
library;

export 'scene_code_io.dart' if (dart.library.js_interop) 'scene_code_web.dart';
