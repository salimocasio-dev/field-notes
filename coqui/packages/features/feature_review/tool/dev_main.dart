// Repaso on the fakes:
//   flutter run -d chrome -t tool/dev_main.dart
// Use ?seed=<name> to load a different progress seed, ?rng=<int> to change
// the random seed, or ?clip=<ms> to change the fake recording length.
import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_review/feature_review.dart';
import 'package:material_ui/material_ui.dart';

import 'dev_data.g.dart';
import 'support/timed_clips.dart';

// Just after the last due date in the curso seed.
const _seedNow = 1795312800001;

class _WallClock implements Clock {
  @override
  int nowMs() => DateTime.now().millisecondsSinceEpoch;
}

Future<Services> _loadServices(Map<String, String> query) async {
  final course = FakeCourseCatalog(
    fetch: (path) async =>
        devCourseFiles[path] ?? (throw StateError('no file $path')),
  );
  await course.load();
  final seed = query['seed'] ?? 'curso';
  final json = devSeeds[seed];
  if (json == null) throw StateError('no seed "$seed"');
  final clipMs = int.tryParse(query['clip'] ?? '') ?? 1200;
  return fakeServices(
    course: course,
    progress: FakeProgressStore(clock: FakeClock(_seedNow), json: json),
    clips: TimedClips(lengthOf: (_) => clipMs),
    clock: _WallClock(),
    rng: FakeRng(int.tryParse(query['rng'] ?? '') ?? 1),
  );
}

// A transparent stand-in lets the lesson exercise image loading on the fakes.
final _bookPicture = MemoryImage(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNgYAAAAAMAASsJTYQAAAAASUVORK5CYII=',
  ),
);

void main() {
  final services = _loadServices(Uri.base.queryParameters);
  final module = ReviewModule(imageProvider: (_) => _bookPicture);
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Coquí Repaso dev',
      theme: coquiTheme(),
      home: Scaffold(
        backgroundColor: NocheColors.lessonGround,
        body: FutureBuilder<Services>(
          future: services,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(child: Text('${snapshot.error}'));
            }
            final loaded = snapshot.data;
            if (loaded == null) return const SizedBox.shrink();
            return module.screenFor(const ReviewRoute(), loaded)!;
          },
        ),
      ),
    ),
  );
}
