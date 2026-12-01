import 'dart:io';

class MissingAssetItem {
  const MissingAssetItem({
    required this.id,
    required this.kind,
    required this.description,
    this.optional = false,
  });

  final String id;
  final String kind;
  final String description;
  final bool optional;
}

class MissingAssetWave {
  const MissingAssetWave({
    required this.waveId,
    required this.title,
    required this.assetKind,
    required this.estimatedCountRange,
    required this.estimatedCreditsRange,
    required this.items,
    this.optional = false,
  });

  final String waveId;
  final String title;
  final String assetKind;
  final String estimatedCountRange;
  final String estimatedCreditsRange;
  final List<MissingAssetItem> items;
  final bool optional;
}

class BaselineAssetCatalog {
  static const int totalBaselineModels = 114;

  static const Map<String, int> baselineCategoryCounts = {
    'animals': 5,
    'bodies_rigged': 10,
    'exteriors_fused': 1,
    'gear_accessories': 14,
    'hair_hollow': 10,
    'props': 68,
    'vehicles': 6,
  };

  static const List<MissingAssetWave> waves = [
    MissingAssetWave(
      waveId: 'kid_toddler_bodies',
      title: 'Kid & Toddler Rigged Bodies',
      assetKind: 'rigged',
      estimatedCountRange: '3-4',
      estimatedCreditsRange: '~90-120 cr',
      items: [
        MissingAssetItem(
          id: 'body_kid_overalls',
          kind: 'rigged',
          description: 'Toddler/kid overalls & romper body (24-bone rig)',
        ),
        MissingAssetItem(
          id: 'body_kid_dress',
          kind: 'rigged',
          description: 'Kid skirt/dress body (24-bone rig)',
        ),
        MissingAssetItem(
          id: 'body_kid_pajamas',
          kind: 'rigged',
          description: 'Kid hoodie/pajamas body (24-bone rig)',
        ),
        MissingAssetItem(
          id: 'body_toddler_romper',
          kind: 'rigged',
          description: 'Toddler proportion variant body (24-bone rig)',
          optional: true,
        ),
      ],
    ),
    MissingAssetWave(
      waveId: 'home_pr_props',
      title: 'Home & Puerto Rico Story Props',
      assetKind: 'static',
      estimatedCountRange: '10-12',
      estimatedCreditsRange: '~240-290 cr',
      items: [
        MissingAssetItem(
          id: 'prop_dining_table',
          kind: 'static',
          description: 'Wooden family dining table',
        ),
        MissingAssetItem(
          id: 'prop_retro_radio',
          kind: 'static',
          description: 'Retro tabletop radio',
        ),
        MissingAssetItem(
          id: 'prop_fan_abanico',
          kind: 'static',
          description: 'Floor or desk fan (el abanico)',
        ),
        MissingAssetItem(
          id: 'prop_bills_stack',
          kind: 'static',
          description: 'Unopened bills / envelopes stack',
        ),
        MissingAssetItem(
          id: 'prop_dirty_dishes',
          kind: 'static',
          description: 'Piled dirty dishes',
        ),
        MissingAssetItem(
          id: 'prop_zafacon',
          kind: 'static',
          description: 'Separate trash bin (el zafacon)',
        ),
        MissingAssetItem(
          id: 'prop_frisa',
          kind: 'static',
          description: 'Folded blanket (la frisa)',
        ),
        MissingAssetItem(
          id: 'prop_mop',
          kind: 'static',
          description: 'Floor mop (mapear)',
        ),
        MissingAssetItem(
          id: 'prop_mailbox',
          kind: 'static',
          description: 'Separate mailbox with animatable flag',
        ),
        MissingAssetItem(
          id: 'prop_rice_beans',
          kind: 'static',
          description: 'Rice and beans hero plate (arroz con habichuelas)',
        ),
        MissingAssetItem(
          id: 'prop_piragua',
          kind: 'static',
          description: 'Puerto Rican piragua shaved-ice hero prop',
        ),
      ],
    ),
    MissingAssetWave(
      waveId: 'exteriors_architecture_nature',
      title: 'Town Exteriors, Architecture & Nature',
      assetKind: 'static',
      estimatedCountRange: '~56',
      estimatedCreditsRange: 'wave-staged',
      items: [
        MissingAssetItem(
          id: 'bldg_colmado',
          kind: 'static',
          description: 'Neighborhood colmado corner store exterior',
        ),
        MissingAssetItem(
          id: 'bldg_fonda',
          kind: 'static',
          description: 'Fonda / neighborhood cafe exterior',
        ),
        MissingAssetItem(
          id: 'bldg_home',
          kind: 'static',
          description: 'Puerto Rican concrete home with balcony exterior',
        ),
        MissingAssetItem(
          id: 'bldg_apt',
          kind: 'static',
          description: 'Multi-story apartment facade exterior',
        ),
        MissingAssetItem(
          id: 'bldg_plaza_gazebo',
          kind: 'static',
          description: 'Town plaza gazebo exterior',
        ),
        MissingAssetItem(
          id: 'ext_facade_modular',
          kind: 'static',
          description: 'Modular shutters, awnings, ironwork balcony details',
        ),
        MissingAssetItem(
          id: 'ext_tree_flamboyan',
          kind: 'static',
          description: 'Flamboyan tree (plaza/nature)',
        ),
        MissingAssetItem(
          id: 'ext_tree_palm',
          kind: 'static',
          description: 'Coconut palm tree (plaza/nature)',
        ),
        MissingAssetItem(
          id: 'ext_plaza_fountain',
          kind: 'static',
          description: 'Town plaza fountain',
        ),
        MissingAssetItem(
          id: 'ext_bench',
          kind: 'static',
          description: 'Plaza bench',
        ),
        MissingAssetItem(
          id: 'ext_street_lamp',
          kind: 'static',
          description: 'Street lamp post',
        ),
        MissingAssetItem(
          id: 'ext_crosswalk',
          kind: 'static',
          description: 'Street crosswalk & curb segment',
        ),
      ],
    ),
    MissingAssetWave(
      waveId: 'wave2_cleanups',
      title: 'Wave 2 Optional Re-bakes & Splits',
      assetKind: 'mixed',
      estimatedCountRange: '2',
      estimatedCreditsRange: 'optional',
      optional: true,
      items: [
        MissingAssetItem(
          id: 'veh_moto_red',
          kind: 'static',
          description: 'Smooth-clay re-bake of red scooter/moto',
          optional: true,
        ),
        MissingAssetItem(
          id: 'ext_street_set',
          kind: 'static',
          description:
              'Split fused ext_street_set.glb into separate bin/mailbox/bench',
          optional: true,
        ),
      ],
    ),
  ];
}

Map<String, dynamic> auditMissingAssets(Directory? inputDir) {
  final presentIds = <String>{};
  final presentPaths = <String>[];

  if (inputDir != null && inputDir.existsSync()) {
    final files =
        inputDir
            .listSync(recursive: true, followLinks: false)
            .whereType<File>()
            .where((f) => f.path.toLowerCase().endsWith('.glb'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    for (final f in files) {
      final name = f.uri.pathSegments.last;
      final stem = name.substring(0, name.length - 4);
      final normalized = stem.replaceFirst(
        RegExp(r'_(rigged|walk|walking|run|running)$'),
        '',
      );
      presentIds.add(normalized);
      presentPaths.add(name);
    }
  }

  final presentSorted = presentIds.toList()..sort();
  final wavesReport = <Map<String, dynamic>>[];
  var totalMissingItems = 0;

  for (final wave in BaselineAssetCatalog.waves) {
    final itemReports = <Map<String, dynamic>>[];
    var presentInWave = 0;
    var missingInWave = 0;
    for (final item in wave.items) {
      final isPresent = presentIds.any(
        (p) => p == item.id || p.startsWith('${item.id}_'),
      );
      if (isPresent) {
        presentInWave++;
      } else {
        missingInWave++;
        totalMissingItems++;
      }
      itemReports.add({
        'description': item.description,
        'id': item.id,
        'kind': item.kind,
        'optional': item.optional,
        'status': isPresent ? 'present' : 'missing',
      });
    }
    wavesReport.add({
      'assetKind': wave.assetKind,
      'estimatedCountRange': wave.estimatedCountRange,
      'estimatedCreditsRange': wave.estimatedCreditsRange,
      'items': itemReports,
      'missingCount': missingInWave,
      'optional': wave.optional,
      'presentCount': presentInWave,
      'title': wave.title,
      'waveId': wave.waveId,
    });
  }

  return {
    'baselineCatalog': {
      'categoryCounts': BaselineAssetCatalog.baselineCategoryCounts,
      'totalModels': BaselineAssetCatalog.totalBaselineModels,
    },
    'creditsSpent': 0,
    'inputDirectory': inputDir?.path ?? '',
    'missingWaveTrackedItems': totalMissingItems,
    'missingWaves': wavesReport,
    'presentFiles': presentPaths,
    'presentModelsCount': presentSorted.length,
    'requiresSalimApproval': true,
  };
}
