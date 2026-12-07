import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:coqui_content/src/content_catalog.dart';
import 'package:coqui_content/src/split_story.dart';
import 'package:coqui_contracts/coqui_contracts.dart';

part 'town_pack/town_pack_dialogue_validator.dart';
part 'town_pack/town_pack_layer_parser.dart';
part 'town_pack/town_pack_layout_validator.dart';
part 'town_pack/town_pack_merger.dart';
part 'town_pack/town_pack_models.dart';
part 'town_pack/town_pack_room_validator.dart';
part 'town_pack/town_pack_validator.dart';

const _maxInheritanceDepth = 8;

/// Loads, merges (`"extends"`), and strictly validates Town content packs.
///
/// For optional overlay files not explicitly named in `manifest.files`, any
/// error thrown by [FetchText] is treated as file absence (matching
/// [ContentCatalog]), whereas listing a file in `manifest.files` or
/// `manifest.rooms` makes fetch errors hard `missing_file` validation failures.
final class TownPackLoader {
  const TownPackLoader(this._fetch, {this.basePath = ''});

  final FetchText _fetch;
  final String basePath;

  String _joinPackPath(String packCode, String relativePath) {
    final prefix = basePath.replaceAll(RegExp(r'^/+|/+$'), '');
    return prefix.isEmpty
        ? '$packCode/$relativePath'
        : '$prefix/$packCode/$relativePath';
  }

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

    final manifestsBottomUp = <_ParsedManifest>[];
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

      final manifestPath = _joinPackPath(currentCode, 'manifest.json');
      final decoded = await _fetchJson(
        manifestPath,
        requiredFile: true,
        issues: issues,
      );
      if (decoded == null) {
        throw TownPackValidationException(packCode, issues);
      }
      if (decoded is! Map) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_json',
            path: manifestPath,
            message: 'Manifest must decode to a JSON object.',
          ),
        );
        throw TownPackValidationException(packCode, issues);
      }

      final parsed = _parseManifest(
        currentCode,
        manifestPath,
        _stringKeyMap(decoded),
        issues,
      );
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

    final layers = <_LayerData>[];
    var hasFatalLoadIssue = false;

    for (final manifest in manifestsTopDown) {
      final layer = await _loadLayer(manifest, issues);
      if (layer == null) {
        hasFatalLoadIssue = true;
      } else {
        layers.add(layer);
      }
    }

    if (hasFatalLoadIssue) {
      throw TownPackValidationException(packCode, issues);
    }

    final merged = _mergeLayers(layers);
    final validated = _validateMergedPack(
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
