import 'dart:async';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/character_preview_stage.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Full-screen Noche Character Creator for first-time Town entry and the Home
/// mirror & closet editor.
class CharacterCreatorScreen extends StatefulWidget {
  const CharacterCreatorScreen({
    super.key,
    required this.services,
    this.initialAppearance,
    this.learnerLevel,
    this.isEditMode = false,
    this.isGrowUpTransition = false,
    this.persistOnConfirm = true,
    this.confirmButtonLabel,
    this.errorText,
    this.errorBannerKey,
    this.onSaved,
    this.onBack,
    this.spritePack,
    this.onFrameRendered,
  });

  static const Key screenKey = ValueKey<String>(
    'town_character_creator_screen',
  );
  static const Key backButtonKey = ValueKey<String>(
    'town_character_creator_back',
  );
  static const Key sexPickerKey = ValueKey<String>(
    'town_character_creator_sex',
  );
  static const Key turnLeftKey = CharacterPreviewStage.turnLeftKey;
  static const Key turnRightKey = CharacterPreviewStage.turnRightKey;
  static const Key poseToggleKey = CharacterPreviewStage.poseToggleKey;
  static const Key confirmButtonKey = ValueKey<String>(
    'town_character_creator_confirm',
  );
  static const Key previewStageKey = ValueKey<String>(
    'town_character_creator_preview_stage',
  );

  final Services services;
  final CharacterAppearance? initialAppearance;
  final CefrLevel? learnerLevel;
  final bool isEditMode;
  final bool isGrowUpTransition;
  final bool persistOnConfirm;
  final String? confirmButtonLabel;
  final String? errorText;
  final Key? errorBannerKey;
  final FutureOr<void> Function(CharacterAppearance)? onSaved;
  final VoidCallback? onBack;
  final CreatorSpritePack? spritePack;
  final ValueChanged<Uint32List>? onFrameRendered;

  @override
  State<CharacterCreatorScreen> createState() => _CharacterCreatorScreenState();
}

class _CharacterCreatorScreenState extends State<CharacterCreatorScreen> {
  late CharacterAppearance _appearance;
  late bool _wasKidStage;
  CreatorDirection _direction = CreatorDirection.front;
  CreatorPose _pose = CreatorPose.idle;
  CreatorSpritePack? _spritePack;
  bool _saving = false;

  CefrLevel get _learnerLevel =>
      widget.learnerLevel ??
      widget.services.townEngine?.state.learnerLevel ??
      (CreatorCatalog.isAdultBodyId(widget.initialAppearance?.bodyId)
          ? CefrLevel.a2
          : CefrLevel.a1);

  bool get _isKidStage => CreatorCatalog.isKidLevel(_learnerLevel);

  @override
  void initState() {
    super.initState();
    _wasKidStage = _isKidStage;
    final raw =
        widget.initialAppearance ??
        widget.services.townEngine?.state.appearance ??
        CreatorCatalog.defaultAppearanceForLevel(_learnerLevel);
    _appearance = CreatorCatalog.normalizeAppearance(
      raw,
      learnerLevel: _learnerLevel,
    );
    _spritePack = widget.spritePack;
    if (_spritePack == null) {
      final cached = CreatorSpritePack.loadedAngledOrNull;
      if (cached != null) {
        _spritePack = cached;
      } else {
        CreatorSpritePack.loadAngled()
            .catchError((Object _) => CreatorSpritePack.load())
            .then((pack) {
              if (!mounted || _spritePack != null) return;
              setState(() => _spritePack = pack);
            });
      }
    }
  }

  @override
  void didUpdateWidget(CharacterCreatorScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final isNowKid = _isKidStage;
    if (_wasKidStage != isNowKid) {
      _appearance = (_wasKidStage && !isNowKid)
          ? CreatorCatalog.transitionKidToAdultAppearance(_appearance)
          : CreatorCatalog.normalizeAppearance(
              _appearance,
              learnerLevel: _learnerLevel,
            );
      _wasKidStage = isNowKid;
    }
    if (!identical(oldWidget.spritePack, widget.spritePack) &&
        widget.spritePack != null) {
      _spritePack = widget.spritePack;
    }
  }

  void _updateAppearance(CharacterAppearance next) {
    setState(
      () => _appearance = CreatorCatalog.normalizeAppearance(
        next,
        learnerLevel: _learnerLevel,
      ),
    );
  }

  void _toggleGear(String gearId) {
    final current = _appearance.gearIds.toSet();
    if (current.contains(gearId)) {
      current.remove(gearId);
    } else {
      current.add(gearId);
    }
    _updateAppearance(_appearance.copyWith(gearIds: current.toList()));
  }

  bool get _showBack =>
      widget.isEditMode || widget.isGrowUpTransition || widget.onBack != null;

  void _handleBack() {
    if (widget.onBack != null) {
      widget.onBack!();
      return;
    }
    widget.services.nav.back();
  }

  Future<void> _handleConfirm() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final savedAppearance = _appearance;
      if (widget.persistOnConfirm) {
        widget.services.townEngine?.dispatch(UpdateAppearance(savedAppearance));
        await TownSaveStore.persistAppearance(
          store: widget.services.storage(TownSaveStore.storageSpace),
          appearance: savedAppearance,
          engine: widget.services.townEngine,
          clock: widget.services.clock,
          lifeStage: _isKidStage
              ? TownSaveStore.lifeStageKid
              : TownSaveStore.lifeStageAdult,
          movedOut: widget.isGrowUpTransition || !_isKidStage,
        );
      }
      if (!mounted) return;
      await widget.onSaved?.call(savedAppearance);
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Widget _buildHeader() => SizedBox(
    height: 64,
    child: Padding(
      padding: EdgeInsetsDirectional.fromSTEB(_showBack ? 8 : 16, 0, 16, 0),
      child: Row(
        children: [
          if (_showBack) ...[
            Pressable(
              key: CharacterCreatorScreen.backButtonKey,
              semanticLabel: TownWording.back,
              onPressed: _handleBack,
              builder: (context, _) => const SizedBox.square(
                dimension: NocheSize.touch,
                child: Center(
                  child: NocheIcon(
                    NocheIcons.back,
                    size: 24,
                    color: NocheColors.text,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              TownWording.creatorTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NocheType.pageTitle.copyWith(color: NocheColors.text),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildPreviewStage() => CharacterPreviewStage(
    key: CharacterCreatorScreen.previewStageKey,
    appearance: _appearance,
    direction: _direction,
    pose: _pose,
    spritePack: _spritePack,
    reduceMotion: widget.services.reduceMotion,
    onTurnLeft: () => setState(() => _direction = _direction.turnLeft()),
    onTurnRight: () => setState(() => _direction = _direction.turnRight()),
    onPoseChanged: (pose) => setState(() => _pose = pose),
    onFrameRendered: widget.onFrameRendered,
  );

  Widget _buildPickersContent() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ExcludeSemantics(
        child: Text(
          TownWording.sexLabel.toUpperCase(),
          style: NocheType.label.copyWith(color: NocheColors.label),
        ),
      ),
      const SizedBox(height: NocheSize.grid),
      NocheSegmented<CharacterSex>(
        key: CharacterCreatorScreen.sexPickerKey,
        padding: EdgeInsetsDirectional.zero,
        backgroundColor: NocheColors.panel,
        semanticLabel: TownWording.sexLabel,
        selected: _appearance.sex,
        onChanged: (sex) => _updateAppearance(_appearance.copyWith(sex: sex)),
        options: [
          NocheSegmentOption<CharacterSex>(
            value: CharacterSex.male,
            label: _isKidStage ? TownWording.sexBoy : TownWording.sexMale,
          ),
          NocheSegmentOption<CharacterSex>(
            value: CharacterSex.female,
            label: _isKidStage ? TownWording.sexGirl : TownWording.sexFemale,
          ),
        ],
      ),
      const SizedBox(height: 18),
      CharacterSwatchBar(
        label: TownWording.skinToneLabel,
        showPanel: false,
        options: TownCharacterSwatches.skinTones,
        selectedId: _appearance.skinToneId,
        onSelected: (id) =>
            _updateAppearance(_appearance.copyWith(skinToneId: id)),
      ),
      const SizedBox(height: 18),
      CharacterSwatchBar(
        label: TownWording.hairColorLabel,
        showPanel: false,
        options: TownCharacterSwatches.hairColors,
        selectedId: _appearance.hairColorId,
        onSelected: (id) =>
            _updateAppearance(_appearance.copyWith(hairColorId: id)),
      ),
      const SizedBox(height: 18),
      CharacterSwatchBar(
        label: TownWording.topColorLabel,
        showPanel: false,
        options: TownCharacterSwatches.primaryColors,
        selectedId: _appearance.primaryColorId,
        onSelected: (id) =>
            _updateAppearance(_appearance.copyWith(primaryColorId: id)),
      ),
      const SizedBox(height: 18),
      CharacterSwatchBar(
        label: TownWording.bottomColorLabel,
        showPanel: false,
        options: TownCharacterSwatches.accentColors,
        selectedId: _appearance.accentColorId,
        onSelected: (id) =>
            _updateAppearance(_appearance.copyWith(accentColorId: id)),
      ),
      const SizedBox(height: 18),
      CharacterPartPicker(
        label: TownWording.outfitLabel,
        category: CharacterPartCategory.body,
        scrollableRow: true,
        options: CreatorCatalog.bodiesForLevel(_learnerLevel),
        selectedId: _appearance.bodyId,
        onSelected: (id) => _updateAppearance(_appearance.copyWith(bodyId: id)),
      ),
      const SizedBox(height: 18),
      CharacterPartPicker(
        label: TownWording.hairStyleLabel,
        category: CharacterPartCategory.hairStyle,
        scrollableRow: true,
        options: CreatorCatalog.hairStyles,
        selectedId: _appearance.hairId,
        onSelected: (id) => _updateAppearance(_appearance.copyWith(hairId: id)),
      ),
      const SizedBox(height: 18),
      CharacterPartPicker.multi(
        label: TownWording.gearLabel,
        hint: TownWording.gearHint,
        category: CharacterPartCategory.gear,
        scrollableRow: true,
        options: CreatorCatalog.gear,
        selectedIds: _appearance.gearIds.toSet(),
        onToggled: _toggleGear,
      ),
    ],
  );

  Widget _buildErrorBanner() => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
    child: Container(
      key: widget.errorBannerKey,
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 14,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: NocheColors.otherSoft,
        borderRadius: BorderRadius.circular(NocheSize.tileRadius),
        border: Border.all(color: NocheColors.other, width: 1),
      ),
      child: Text(
        widget.errorText!,
        style: NocheType.bodySmall.copyWith(color: NocheColors.text),
      ),
    ),
  );

  Widget _buildConfirmBar(String confirmLabel) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 16),
    child: NochePrimaryButton(
      key: CharacterCreatorScreen.confirmButtonKey,
      label: confirmLabel,
      onPressed: _saving ? null : _handleConfirm,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final confirmLabel =
        widget.confirmButtonLabel ??
        (widget.isEditMode ? TownWording.saveButton : TownWording.startButton);
    final hasError = widget.errorText != null && widget.errorText!.isNotEmpty;

    return PopScope(
      canPop: _showBack && widget.onBack == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_showBack) {
          _handleBack();
        }
      },
      child: ColoredBox(
        key: CharacterCreatorScreen.screenKey,
        color: NocheColors.ground,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxHeight < 520) {
                return SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildHeader(),
                      Padding(
                        padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: 16,
                        ),
                        child: _buildPreviewStage(),
                      ),
                      Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          16,
                          16,
                          16,
                          16,
                        ),
                        child: _buildPickersContent(),
                      ),
                      if (hasError) _buildErrorBanner(),
                      _buildConfirmBar(confirmLabel),
                    ],
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(),
                  Padding(
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 16,
                    ),
                    child: _buildPreviewStage(),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        16,
                        16,
                        16,
                        16,
                      ),
                      child: _buildPickersContent(),
                    ),
                  ),
                  if (hasError) _buildErrorBanner(),
                  _buildConfirmBar(confirmLabel),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
