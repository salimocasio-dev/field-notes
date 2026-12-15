// Packs the Character Creator bundle (bodies, hairs, gear) from baked sheets.
//
// Usage, at coqui/:
//   dart run tool/pack_town_creator_sprites.dart --input <baked> [--input <baked> ...] \
//       --output <dir> [--exclude <csv of ids>] [--angled] [--smooth] [--poses <csv>]
//
// --input     a baked folder (manifest.json + sprites/). Repeat it: a later
//             folder wins per asset. A `_rigged` suffix on an id is ignored.
// --output    where creator_manifest.json and creator_sprites.bin are written.
//             Refused inside a package: a `feature_town` story commits them.
// --exclude   ids to leave out (used to reproduce the committed files).
// --angled    pack an --angled-characters bake into creator_angled_manifest.json
//             and creator_angled_sprites.bin.
//
// See tool/town_baker/README.md.

import 'dart:io';

import 'town_baker/creator_sprite_packer.dart';

export 'town_baker/creator_sprite_packer.dart';

const _usage =
    'Usage: dart run tool/pack_town_creator_sprites.dart --input <baked> '
    '[--input <baked> ...] --output <dir> [--exclude <csv>] [--angled] [--smooth] [--poses <csv>]\n'
    '  Baked cells must share the same width and height.\n'
    '  --angled  Pack the eight 30° views baked with --angled-characters.\n'
    '  --smooth  With --angled, write v2 creator_smooth_angled PNG cells and masks.\n'
    '  --poses   With --smooth, select body poses (default idle,walk,run).';

/// Returns the exit code: 0 done, 1 error, 2 usage error.
int runPackTownCreatorSprites(
  List<String> args, {
  required StringSink out,
  required StringSink err,
}) {
  final inputs = <String>[];
  String? output;
  final exclude = <String>{};
  Set<String>? poses;
  var angled = false;
  var smooth = false;
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    switch (a) {
      case '-h' || '--help':
        out.writeln(_usage);
        return 0;
      case '--angled':
        angled = true;
      case '--smooth':
        smooth = true;
      case '--input' || '--output' || '--exclude' || '--poses':
        if (i + 1 >= args.length ||
            (a == '--poses' && args[i + 1].startsWith('--'))) {
          err.writeln('Error: $a needs a value\n$_usage');
          return 2;
        }
        final v = args[++i];
        switch (a) {
          case '--input':
            inputs.add(v);
          case '--output':
            output = v;
          case '--poses':
            (poses ??= {}).addAll(v.split(',').map((s) => s.trim()));
          default:
            exclude.addAll(
              v.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty),
            );
        }
      default:
        err.writeln('Error: unknown argument $a\n$_usage');
        return 2;
    }
  }
  if (inputs.isEmpty || output == null) {
    err.writeln('Error: --input and --output are required\n$_usage');
    return 2;
  }
  final outDir = Directory(output);
  if (outputInsidePackage(outDir)) {
    err.writeln(
      'Error: $output is inside a package. Write somewhere else; a feature_town '
      'story commits the two files.',
    );
    return 1;
  }
  final CreatorPack pack;
  try {
    pack = packCreatorSprites(
      [for (final p in inputs) Directory(p)],
      exclude: exclude,
      angled: angled,
      smooth: smooth,
      poses: poses,
    );
  } on CreatorPackError catch (e) {
    err.writeln('Error: $e');
    return 1;
  }
  outDir.createSync(recursive: true);
  final prefix = smooth
      ? 'creator_smooth_angled'
      : (angled ? 'creator_angled' : 'creator');
  File('$output/${prefix}_manifest.json').writeAsStringSync(pack.manifestJson);
  File('$output/${prefix}_sprites.bin').writeAsBytesSync(pack.bin);
  out.writeln(
    'Packed creator bundle (${pack.cellSize.width}x${pack.cellSize.height}): '
    'manifest ${pack.manifestJson.length} bytes, '
    'sprites ${pack.bin.length} bytes',
  );
  return 0;
}

void main(List<String> args) {
  exitCode = runPackTownCreatorSprites(args, out: stdout, err: stderr);
}
