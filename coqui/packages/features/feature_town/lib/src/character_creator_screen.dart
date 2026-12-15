import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointerDeviceKind;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/character_preview_stage.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter/gestures.dart'
    show GestureBinding, PointerScrollEvent, PointerSignalEvent;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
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
  static const Key twoColumnLayoutKey = ValueKey<String>(
    'town_character_creator_two_column',
  );
  static const Key controlsScrollKey = ValueKey<String>(
    'town_character_creator_controls_scroll',
  );

  static Key horizontalAffordanceKey(CharacterPartCategory category) =>
      ValueKey<String>('town_creator_row_scroll_${category.name}');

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
  late final ScrollController _controlsScrollController;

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
    _controlsScrollController = ScrollController();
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

  @override
  void dispose() {
    _controlsScrollController.dispose();
    super.dispose();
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

  Widget _buildPreviewStage({double height = 264.0}) => CharacterPreviewStage(
    key: CharacterCreatorScreen.previewStageKey,
    appearance: _appearance,
    direction: _direction,
    pose: _pose,
    spritePack: _spritePack,
    reduceMotion: widget.services.reduceMotion,
    height: height,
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
      _ScrollAffordancePartRow(
        category: CharacterPartCategory.body,
        semanticLabel: TownWording.outfitLabel,
        child: CharacterPartPicker(
          label: TownWording.outfitLabel,
          category: CharacterPartCategory.body,
          scrollableRow: true,
          showEndFade: false,
          options: CreatorCatalog.bodiesForLevel(_learnerLevel),
          selectedId: _appearance.bodyId,
          onSelected: (id) =>
              _updateAppearance(_appearance.copyWith(bodyId: id)),
        ),
      ),
      const SizedBox(height: 18),
      _ScrollAffordancePartRow(
        category: CharacterPartCategory.hairStyle,
        semanticLabel: TownWording.hairStyleLabel,
        child: CharacterPartPicker(
          label: TownWording.hairStyleLabel,
          category: CharacterPartCategory.hairStyle,
          scrollableRow: true,
          showEndFade: false,
          options: CreatorCatalog.hairStyles,
          selectedId: _appearance.hairId,
          onSelected: (id) =>
              _updateAppearance(_appearance.copyWith(hairId: id)),
        ),
      ),
      const SizedBox(height: 18),
      _ScrollAffordancePartRow(
        category: CharacterPartCategory.gear,
        semanticLabel: TownWording.gearLabel,
        child: CharacterPartPicker.multi(
          label: TownWording.gearLabel,
          hint: TownWording.gearHint,
          category: CharacterPartCategory.gear,
          scrollableRow: true,
          showEndFade: false,
          options: CreatorCatalog.gear,
          selectedIds: _appearance.gearIds.toSet(),
          onToggled: _toggleGear,
        ),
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
              if (constraints.maxWidth >= 760) {
                final stageHeight = constraints.maxHeight >= 660
                    ? 320.0
                    : 264.0;
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1120),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildHeader(),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsetsDirectional.fromSTEB(
                              24,
                              8,
                              24,
                              16,
                            ),
                            child: Row(
                              key: CharacterCreatorScreen.twoColumnLayoutKey,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(
                                  width: math.min(
                                    400.0,
                                    constraints.maxWidth * 0.36,
                                  ),
                                  child: LayoutBuilder(
                                    builder: (context, colConstraints) =>
                                        SingleChildScrollView(
                                          child: ConstrainedBox(
                                            constraints: BoxConstraints(
                                              minHeight:
                                                  colConstraints.maxHeight,
                                            ),
                                            child: Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                _buildPreviewStage(
                                                  height: stageHeight,
                                                ),
                                                if (hasError)
                                                  _buildErrorBanner(),
                                                const SizedBox(height: 12),
                                                _buildConfirmBar(confirmLabel),
                                              ],
                                            ),
                                          ),
                                        ),
                                  ),
                                ),
                                const SizedBox(width: 28),
                                Expanded(
                                  child: Scrollbar(
                                    controller: _controlsScrollController,
                                    thumbVisibility: true,
                                    child: SingleChildScrollView(
                                      key: CharacterCreatorScreen
                                          .controlsScrollKey,
                                      controller: _controlsScrollController,
                                      padding:
                                          const EdgeInsetsDirectional.fromSTEB(
                                            0,
                                            4,
                                            14,
                                            16,
                                          ),
                                      child: _buildPickersContent(),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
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

class _ScrollAffordancePartRow extends StatefulWidget {
  const _ScrollAffordancePartRow({
    required this.category,
    required this.semanticLabel,
    required this.child,
  });

  final CharacterPartCategory category;
  final String semanticLabel;
  final Widget child;

  @override
  State<_ScrollAffordancePartRow> createState() =>
      _ScrollAffordancePartRowState();
}

class _ScrollAffordancePartRowState extends State<_ScrollAffordancePartRow> {
  double _maxExtent = 0.0;
  double _viewportExtent = 0.0;
  double _pixels = 0.0;
  ScrollPosition? _horizontalPosition;

  void _capturePosition(
    BuildContext? notificationContext,
    ScrollMetrics metrics,
  ) {
    if (metrics.axis != Axis.horizontal || notificationContext == null) return;
    final pos = Scrollable.maybeOf(notificationContext)?.position;
    if (pos != null && pos.axis == Axis.horizontal) {
      _horizontalPosition = pos;
    }
  }

  void _scrollBy(double delta) {
    final pos = _horizontalPosition;
    if (pos == null || !pos.hasContentDimensions || pos.maxScrollExtent <= 0) {
      return;
    }
    final next = (pos.pixels + delta)
        .clamp(pos.minScrollExtent, pos.maxScrollExtent)
        .toDouble();
    if ((next - pos.pixels).abs() < 0.5) return;
    pos.jumpTo(next);
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final pos = _horizontalPosition;
    if (pos == null ||
        !pos.hasContentDimensions ||
        pos.maxScrollExtent <= 0.5) {
      return;
    }
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final delta = event.scrollDelta.dx.abs() >= event.scrollDelta.dy.abs()
        ? (isRtl ? -event.scrollDelta.dx : event.scrollDelta.dx)
        : event.scrollDelta.dy;
    if (delta == 0.0) return;
    final canMove =
        (delta > 0 && pos.pixels < pos.maxScrollExtent - 0.5) ||
        (delta < 0 && pos.pixels > pos.minScrollExtent + 0.5);
    if (!canMove) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      _scrollBy(delta);
    });
  }

  void _handleMetrics(ScrollMetrics metrics) {
    if (metrics.axis != Axis.horizontal || !metrics.hasContentDimensions) {
      return;
    }
    final nextMax = metrics.maxScrollExtent;
    final nextViewport = metrics.viewportDimension;
    final nextPixels = metrics.pixels
        .clamp(0.0, math.max(0.0, nextMax))
        .toDouble();
    if ((nextMax - _maxExtent).abs() < 0.5 &&
        (nextViewport - _viewportExtent).abs() < 0.5 &&
        (nextPixels - _pixels).abs() < 0.5) {
      return;
    }
    void apply() {
      if (!mounted) return;
      setState(() {
        _maxExtent = nextMax;
        _viewportExtent = nextViewport;
        _pixels = nextPixels;
      });
    }

    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => apply());
    } else {
      apply();
    }
  }

  @override
  Widget build(BuildContext context) {
    final showTrack = _maxExtent > 1.0 && _viewportExtent > 0.0;
    final total = _maxExtent + _viewportExtent;
    final thumbFraction = showTrack
        ? (_viewportExtent / total).clamp(0.16, 1.0).toDouble()
        : 1.0;
    final scrollProgress = showTrack
        ? (_pixels / _maxExtent).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final canScrollBackward = showTrack && _pixels > 1.0;
    final canScrollForward = showTrack && _pixels < _maxExtent - 1.0;
    final step = (_viewportExtent * 0.65).clamp(80.0, 240.0).toDouble();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Listener(
          onPointerSignal: _handlePointerSignal,
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(
              dragDevices: const {
                PointerDeviceKind.touch,
                PointerDeviceKind.mouse,
                PointerDeviceKind.trackpad,
                PointerDeviceKind.stylus,
              },
            ),
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: (n) {
                _capturePosition(n.context, n.metrics);
                _handleMetrics(n.metrics);
                return false;
              },
              child: NotificationListener<ScrollUpdateNotification>(
                onNotification: (n) {
                  _capturePosition(n.context, n.metrics);
                  _handleMetrics(n.metrics);
                  return false;
                },
                child: widget.child,
              ),
            ),
          ),
        ),
        if (showTrack) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              _CreatorScrollChevron(
                key: ValueKey<String>(
                  'town_creator_scroll_back_${widget.category.name}',
                ),
                enabled: canScrollBackward,
                forward: false,
                semanticLabel: TownWording.scrollOptionsBackSemantic(
                  widget.semanticLabel,
                ),
                onTap: () => _scrollBy(-step),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: ExcludeSemantics(
                  child: SizedBox(
                    key: CharacterCreatorScreen.horizontalAffordanceKey(
                      widget.category,
                    ),
                    height: 4,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final trackW = math.max(1.0, constraints.maxWidth);
                        final thumbW = (trackW * thumbFraction)
                            .clamp(16.0, trackW)
                            .toDouble();
                        final startOffset = (trackW - thumbW) * scrollProgress;
                        return Stack(
                          children: [
                            Positioned.fill(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: NocheColors.line,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                            PositionedDirectional(
                              start: startOffset,
                              top: 0,
                              bottom: 0,
                              width: thumbW,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: NocheColors.label,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _CreatorScrollChevron(
                key: ValueKey<String>(
                  'town_creator_scroll_forward_${widget.category.name}',
                ),
                enabled: canScrollForward,
                forward: true,
                semanticLabel: TownWording.scrollOptionsForwardSemantic(
                  widget.semanticLabel,
                ),
                onTap: () => _scrollBy(step),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _CreatorScrollChevron extends StatelessWidget {
  const _CreatorScrollChevron({
    super.key,
    required this.enabled,
    required this.forward,
    required this.semanticLabel,
    required this.onTap,
  });

  final bool enabled;
  final bool forward;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final icon = NocheIcon(
      NocheIcons.back,
      size: 14,
      color: enabled ? NocheColors.text : NocheColors.dimLine,
    );
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onTap : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Center(
            child: Container(
              constraints: const BoxConstraints(minWidth: 28, minHeight: 24),
              alignment: AlignmentDirectional.center,
              decoration: BoxDecoration(
                color: enabled ? NocheColors.panel : NocheColors.ground,
                borderRadius: BorderRadius.circular(NocheSize.grid),
                border: Border.all(
                  color: enabled ? NocheColors.line : NocheColors.dimLine,
                ),
              ),
              child: forward ? Transform.flip(flipX: true, child: icon) : icon,
            ),
          ),
        ),
      ),
    );
  }
}
