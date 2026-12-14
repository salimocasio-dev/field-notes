import 'dart:io';

import 'town_baker/world_sprite_packer.dart';

export 'town_baker/world_sprite_packer.dart';

void _printUsage() {
  stdout.writeln('''
Pure-Dart World Sprite Runtime Packer (ext_*, prop_*, veh_*, ani_*)

Usage:
  dart run tool/pack_town_world_sprites.dart --input <dir> --output <dir> [options]

Options:
  --input <dir>              Baked directory (with manifest.json + sprites/) or sprites/ directory
  --output <dir>             Output directory for the packed manifest and binary
  --manifest <file>          Explicit path to manifest.json (optional)
  --categories <csv>         Comma-separated categories (default: ext,prop,veh,ani)
  --angled                   Pack four 30° diagonal views of props and animals
                             into town_props_angled_manifest.json and town_props_angled_sprites.bin
  --smooth                   With --angled, pack v2 PNG cells for all selected categories
                             into town_world_smooth_angled_manifest.json and
                             town_world_smooth_angled_sprites.bin
  --format <auto|indexed|rgba>
                             Encoding mode (default: auto)
  -h, --help                 Show this help message
''');
}

Set<WorldSpriteCategory> _parseCategories(String raw) {
  final tokens = raw
      .split(',')
      .map((s) => s.trim().toLowerCase())
      .where((s) => s.isNotEmpty)
      .toList();
  if (tokens.isEmpty) {
    throw const FormatException('--categories cannot be empty');
  }
  return {for (final token in tokens) WorldSpriteCategory.parse(token)};
}

void main(List<String> args) {
  String? inputPath;
  String? outputPath;
  String? manifestPath;
  var categories = const {
    WorldSpriteCategory.ext,
    WorldSpriteCategory.prop,
    WorldSpriteCategory.veh,
    WorldSpriteCategory.ani,
  };
  var formatMode = PackFormatMode.auto;
  var angled = false;
  var smooth = false;

  String nextArg(int index, String flag) {
    if (index + 1 >= args.length) {
      stderr.writeln('Error: $flag requires an argument.');
      _printUsage();
      exit(2);
    }
    return args[index + 1];
  }

  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '-h':
      case '--help':
        _printUsage();
        return;
      case '--input':
        inputPath = nextArg(i++, '--input');
      case '--output':
        outputPath = nextArg(i++, '--output');
      case '--manifest':
        manifestPath = nextArg(i++, '--manifest');
      case '--angled':
        angled = true;
      case '--smooth':
        smooth = true;
      case '--categories':
        try {
          categories = _parseCategories(nextArg(i++, '--categories'));
        } on FormatException catch (e) {
          stderr.writeln('Error: ${e.message}');
          _printUsage();
          exit(2);
        }
      case '--format':
        try {
          formatMode = PackFormatMode.parse(nextArg(i++, '--format'));
        } on FormatException catch (e) {
          stderr.writeln('Error: ${e.message}');
          _printUsage();
          exit(2);
        }
      default:
        stderr.writeln('Error: unknown argument "${args[i]}".');
        _printUsage();
        exit(2);
    }
  }

  if (inputPath == null ||
      inputPath.isEmpty ||
      outputPath == null ||
      outputPath.isEmpty) {
    stderr.writeln('Error: --input and --output are required.');
    _printUsage();
    exit(2);
  }

  try {
    final result = packTownWorldSprites(
      WorldSpritePackConfig(
        inputDir: Directory(inputPath),
        outputDir: Directory(outputPath),
        manifestFile: manifestPath != null ? File(manifestPath) : null,
        categories: categories,
        formatMode: formatMode,
        angled: angled,
        smooth: smooth,
      ),
    );
    final countsSummary = WorldSpriteCategory.values
        .map((c) => '${c.id}=${result.categoryCounts[c] ?? 0}')
        .join(', ');
    stdout.writeln(
      'Packed ${result.spriteCount} world sprites ($countsSummary), '
      '${result.totalCells} cells in ${result.elapsedMs} ms',
    );
    stdout.writeln(
      'Manifest (${result.manifestByteLength} bytes): ${result.manifestPath}',
    );
    stdout.writeln(
      'Binary   (${result.binaryByteLength} bytes): ${result.binaryPath}',
    );
  } on Object catch (e) {
    stderr.writeln('Error: $e');
    exit(1);
  }
}
