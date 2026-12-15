import 'package:coqui_content/src/content_catalog.dart'
    show ContentCatalog, FetchText;
import 'package:coqui_content/src/split_story.dart' show isSafeSegment;
import 'package:coqui_content/src/town_pack/town_pack_data.dart'
    show TownPackLayer;
import 'package:coqui_content/src/town_pack/town_pack_layer_parser.dart'
    show TownPackLayerParser, TownPackManifest;
import 'package:coqui_content/src/town_pack/town_pack_merger.dart'
    show mergeLayers;
import 'package:coqui_content/src/town_pack/town_pack_models.dart'
    show LoadedTownPack, TownPackValidationException, TownPackValidationIssue;
import 'package:coqui_content/src/town_pack/town_pack_validator.dart'
    show validateMergedPack;

export 'package:coqui_content/src/town_pack/town_cast_voices.dart'
    show TownCastSpeedPreset, TownCastVoice, TownCastVoices;
export 'package:coqui_content/src/town_pack/town_pack_models.dart'
    show
        LoadedTownPack,
        TownAudioEntry,
        TownPackValidationException,
        TownPackValidationIssue;

const _maxInheritanceDepth = 8;

/// Loads, merges (`"extends"`), and strictly validates Town content packs.
///
/// Each layer fetches signs, audioManifest, houseTurns, and castVoices only when
/// listed in its own `manifest.files`. A castVoices file supplies a complete
/// table that replaces any inherited table. For other undeclared overlay files,
/// a [FetchText] error counts as absence (matching [ContentCatalog]). A fetch
/// error for a file listed in `manifest.files` or `manifest.rooms` produces a
/// `missing_file` validation failure.
final class TownPackLoader {
  const TownPackLoader(this._fetch, {this.basePath = ''});

  final FetchText _fetch;
  final String basePath;

  /// Loads and validates [packCode] along with any `"extends"` base layers.
  Future<LoadedTownPack> load(String packCode) async {
    final issues = <TownPackValidationIssue>[];
    if (!isSafeSegment(packCode)) {
      throw TownPackValidationException(packCode, [
        TownPackValidationIssue(
          code: 'invalid_pack_code',
          path: 'packCode',
          message: 'Unsafe or empty pack code "$packCode".',
        ),
      ]);
    }

    final parser = TownPackLayerParser(_fetch, basePath: basePath);
    final manifestsBottomUp = <TownPackManifest>[];
    final visited = <String>{};
    String? currentCode = packCode;

    while (currentCode != null) {
      if (!visited.add(currentCode)) {
        issues.add(
          TownPackValidationIssue(
            code: 'circular_extends',
            path: '$currentCode/manifest.json',
            message: 'Circular pack inheritance involving "$currentCode".',
          ),
        );
        throw TownPackValidationException(packCode, issues);
      }
      if (visited.length > _maxInheritanceDepth) {
        issues.add(
          TownPackValidationIssue(
            code: 'extends_too_deep',
            path: '$currentCode/manifest.json',
            message:
                'Pack inheritance chain exceeds maximum depth of $_maxInheritanceDepth.',
          ),
        );
        throw TownPackValidationException(packCode, issues);
      }

      final parsed = await parser.loadManifest(currentCode, issues);
      if (parsed == null) {
        throw TownPackValidationException(packCode, issues);
      }
      manifestsBottomUp.add(parsed);
      currentCode = parsed.extendsPackCode;
    }

    if (issues.isNotEmpty) {
      throw TownPackValidationException(packCode, issues);
    }

    final manifestsTopDown = manifestsBottomUp.reversed.toList(growable: false);
    final inheritanceChain = [for (final m in manifestsTopDown) m.packCode];
    final leafManifest = manifestsTopDown.last;

    final layers = <TownPackLayer>[];
    var hasFatalLoadIssue = false;

    final results = await Future.wait(
      manifestsTopDown.map((manifest) async {
        final layerIssues = <TownPackValidationIssue>[];
        final layer = await parser.loadLayer(manifest, layerIssues);
        return (layer: layer, issues: layerIssues);
      }),
    );
    for (final result in results) {
      issues.addAll(result.issues);
      final layer = result.layer;
      if (layer == null) {
        hasFatalLoadIssue = true;
      } else {
        layers.add(layer);
      }
    }

    if (hasFatalLoadIssue) {
      throw TownPackValidationException(packCode, issues);
    }

    final merged = mergeLayers(layers);
    final validated = validateMergedPack(
      packCode: packCode,
      extendsPackCode: leafManifest.extendsPackCode,
      inheritanceChain: inheritanceChain,
      merged: merged,
      issues: issues,
    );

    if (issues.isNotEmpty || validated == null) {
      throw TownPackValidationException(packCode, issues);
    }
    return validated;
  }
}
