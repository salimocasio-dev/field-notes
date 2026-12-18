// Builds the two Flutter reference apps (level check, A1 stage exam) into the scratch dir.
//
// The stock dev entries (tool/dev_main.dart, tool/dev_exam_main.dart) cannot reach the audio phases: their
// FakeClipPlayer does not know the fake clip ids, so every recording "couldn't play". The build therefore
// writes two TEMPORARY entries (tool/zz_visual_*.dart) that are the stock entries plus a clip player whose
// play() succeeds after CLIP_MS and a speech listener that always hears a sentence. It also writes a
// web/index.html and sets `uses-material-design` (so icons render, as in the real app).
// None of this touches the repository: coqui/ is only READ. It is copied into a fresh directory under
// os.tmpdir() (the copy is the only thing the script writes into, and the only thing it deletes), and the
// build runs there.
import console from 'node:console';
import process from 'node:process';
import { spawn } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { basename, join, resolve } from 'node:path';
import { FLUTTER_BIN, SCRATCH, here } from './lib.mjs';

export const CLIP_MS = 2500;
export const HEARD = 'yes';
const sourceRoot = resolve(here, '../../../../../../coqui');
const packagePath = 'packages/features/feature_check';
const skipped = new Set(['.dart_tool', 'build', 'node_modules', '.git', '.pub-cache']);

export const FLUTTER_DIRS = { level: join(SCRATCH, 'flutter-level'), exam: join(SCRATCH, 'flutter-exam') };
export const flutterBuilt = () => existsSync(join(FLUTTER_DIRS.level, 'index.html')) && existsSync(join(FLUTTER_DIRS.exam, 'index.html'));

const common = `
import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/feature_check.dart';
import 'package:material_ui/material_ui.dart';

/// Plays any clip successfully after ${String(CLIP_MS)} ms, with no sound.
class _VisualClips extends FakeClipPlayer {
  @override
  Future<bool> play(String clipId, {Duration? limit}) async {
    played.add(clipId);
    playedRates.add(1.0);
    await Future<void>.delayed(const Duration(milliseconds: ${String(CLIP_MS)}));
    return true;
  }

  @override
  Future<bool> playAtRate(String clipId, {double rate = 1.0, Duration? limit}) =>
      play(clipId, limit: limit);
}

/// The fake clock never moves on its own (as in the stock dev entries). The page moves it with
/// window.__coquiAdvance(ms), for what the app waits for by the clock (an examiner's quiet, a paper's time).
/// [examiner]: the stage exam ends an answer after six silent turns once something was heard, so the
/// recogniser hears once, then is silent six turns (the mic test takes the first 'heard'). The level check
/// ends its answers with the Finish button, so there it always hears.
Services _services({required bool examiner}) {
  final clock = FakeClock();
  globalContext.setProperty(
    '__coquiAdvance'.toJS,
    ((JSNumber ms) => clock.advance(Duration(milliseconds: ms.toDartInt))).toJS,
  );
  return fakeServices(
    clock: clock,
    clips: _VisualClips(),
    speech: FakeSpeechListener(
      results: examiner
          ? ['${HEARD}', for (var i = 0; i < 80; i++) ...['${HEARD}', ...List.filled(6, 'none')]]
          : List.filled(400, '${HEARD}'),
    ),
  );
}
`;

const levelMain = `${common}
import 'fake_level_check.dart';
void main() {
  runApp(FeatureDevApp(
    module: CheckModule(levelCheck: buildFakeLevelCheckTest()),
    services: _services(examiner: false),
    route: const LevelCheckRoute(),
  ));
}
`;
const examMain = `${common}
import 'fake_stage_exam.dart';
void main() {
  runApp(FeatureDevApp(
    module: CheckModule(stageExams: {CheckLevel.a1: buildFakeStageExam()}),
    services: _services(examiner: true),
    route: const StageExamRoute(CheckLevel.a1),
  ));
}
`;
// Dart wants imports before declarations.
function ordered(source) {
  const lines = source.split('\n');
  const imports = lines.filter((l) => l.startsWith('import '));
  return [...imports, ...lines.filter((l) => !l.startsWith('import '))].join('\n');
}

function run(cmd, args, cwd, logFile) {
  return new Promise((ok, fail) => {
    const child = spawn(cmd, args, { cwd, env: process.env });
    let log = '';
    child.stdout.on('data', (d) => { log += d; });
    child.stderr.on('data', (d) => { log += d; });
    child.on('close', (code) => {
      writeFileSync(logFile, log);
      if (code === 0) ok(); else fail(new Error(`${cmd} ${args.join(' ')} exited ${String(code)}; see ${logFile}\n${log.slice(-1500)}`));
    });
  });
}

export async function buildFlutter({ force = false, only } = {}) {
  if (!force && flutterBuilt()) return false;
  if (!existsSync(FLUTTER_BIN)) {
    throw new Error(`Flutter builds are missing in ${SCRATCH} and Flutter was not found at ${FLUTTER_BIN}. `
      + 'Set FLUTTER_BIN, or build flutter-level / flutter-exam into the scratch dir (COQUI_VISUAL_SCRATCH).');
  }
  if (resolve(SCRATCH).startsWith(sourceRoot)) throw new Error(`The scratch dir ${SCRATCH} is inside coqui/; the build never writes there.`);
  mkdirSync(SCRATCH, { recursive: true });
  // A private copy of the Flutter workspace: the repository's coqui/ is never written or deleted.
  const copyRoot = mkdtempSync(join(tmpdir(), 'coqui-visual-build-'));
  const coquiRoot = join(copyRoot, 'coqui');
  const pkg = join(coquiRoot, packagePath);
  try {
    cpSync(sourceRoot, coquiRoot, { recursive: true, filter: (from) => !skipped.has(basename(from)) });
    const pubspec = join(pkg, 'pubspec.yaml');
    const pubspecOriginal = readFileSync(pubspec, 'utf8');
    await run(FLUTTER_BIN, ['pub', 'get'], coquiRoot, join(SCRATCH, 'pubget.log'));
    mkdirSync(join(pkg, 'web'), { recursive: true });
    writeFileSync(join(pkg, 'web/index.html'), '<!DOCTYPE html><html lang="en" translate="no"><head><base href="$FLUTTER_BASE_HREF">'
      + '<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover,user-scalable=no">'
      + '<title>feature_check</title><style>html,body{margin:0;background:#0C1926}</style></head>'
      + '<body><script src="flutter_bootstrap.js" async></script></body></html>');
    if (!/uses-material-design/.test(pubspecOriginal)) writeFileSync(pubspec, `${pubspecOriginal}\nflutter:\n  uses-material-design: true\n`);
    writeFileSync(join(pkg, 'tool/zz_visual_level_main.dart'), ordered(levelMain));
    writeFileSync(join(pkg, 'tool/zz_visual_exam_main.dart'), ordered(examMain));
    for (const [name, entry] of [['level', 'zz_visual_level_main.dart'], ['exam', 'zz_visual_exam_main.dart']]) {
      if (only !== undefined && only !== name) continue;
      rmSync(FLUTTER_DIRS[name], { recursive: true, force: true });
      await run(FLUTTER_BIN, ['build', 'web', '--no-web-resources-cdn', '-t', `tool/${entry}`, '--output', FLUTTER_DIRS[name]],
        pkg, join(SCRATCH, `build-${name}.log`));
    }
  } finally {
    rmSync(copyRoot, { recursive: true, force: true });
  }
  return true;
}

if (import.meta.url === `file://${process.argv[1]}`) {
  buildFlutter({ force: process.argv.includes('--force'), only: process.argv.includes('--only') ? process.argv[process.argv.indexOf('--only') + 1] : undefined }).then((built) => { console.log(built ? 'built' : 'already built'); },
    (error) => { console.error(String(error)); process.exit(1); });
}
