import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/character_creator_screen.dart';
import 'package:feature_town/src/character_preview_stage.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_map_screen.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visual_cache.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

enum _TownEntryMode { firstCreator, room, map, editCreator }

/// Entry screen for the Town tab: launches the Character Creator on first
/// entry, or shows the Home preview + Mirror & closet entry point once saved.
class TownEntryScreen extends StatefulWidget {
  const TownEntryScreen({
    super.key,
    required this.services,
    this.spritePack,
    this.roomCache,
    this.onFrameRendered,
  });

  static const Key homeScreenKey = ValueKey<String>('town_home_entry_screen');
  static const Key closetButtonKey = ValueKey<String>(
    'town_mirror_closet_button',
  );

  final Services services;
  final CreatorSpritePack? spritePack;
  final TownRoomVisualCache? roomCache;
  final ValueChanged<Uint32List>? onFrameRendered;

  @override
  State<TownEntryScreen> createState() => _TownEntryScreenState();
}

class _TownEntryScreenState extends State<TownEntryScreen> {
  late _TownEntryMode _mode;
  late CharacterAppearance _appearance;
  CreatorSpritePack? _spritePack;
  bool? _quietModeOverride;
  late final TownRoomVisualCache _ownedRoomCache = TownRoomVisualCache();
  TownPlan? _pendingArrivalPlan;

  TownRoomVisualCache get _effectiveRoomCache =>
      widget.roomCache ?? _ownedRoomCache;

  @override
  void initState() {
    super.initState();
    final store = widget.services.storage(TownSaveStore.storageSpace);
    final saved = TownSaveStore.read(store);
    if (saved != null) {
      widget.services.townEngine?.loadSave(saved);
      _appearance = CreatorCatalog.normalizeAppearance(saved.appearance);
    } else {
      _appearance = CreatorCatalog.normalizeAppearance(
        widget.services.townEngine?.state.appearance ??
            CreatorCatalog.defaultAppearance,
      );
    }
    _mode = TownSaveStore.hasCreatedCharacter(saved)
        ? _TownEntryMode.room
        : _TownEntryMode.firstCreator;

    _spritePack = widget.spritePack;
    if (_spritePack == null) {
      CreatorSpritePack.load().then((pack) {
        if (!mounted || _spritePack != null) return;
        setState(() => _spritePack = pack);
      });
    }
  }

  @override
  void didUpdateWidget(TownEntryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.spritePack, widget.spritePack) &&
        widget.spritePack != null) {
      _spritePack = widget.spritePack;
    }
  }

  void _handleCreatorSaved(CharacterAppearance savedAppearance) {
    setState(() {
      _appearance = savedAppearance;
      _mode = _TownEntryMode.room;
    });
  }

  @override
  Widget build(BuildContext context) {
    switch (_mode) {
      case _TownEntryMode.firstCreator:
        return CharacterCreatorScreen(
          services: widget.services,
          initialAppearance: _appearance,
          isEditMode: false,
          spritePack: _spritePack,
          onSaved: _handleCreatorSaved,
          onFrameRendered: widget.onFrameRendered,
        );
      case _TownEntryMode.editCreator:
        return CharacterCreatorScreen(
          services: widget.services,
          initialAppearance: _appearance,
          isEditMode: true,
          spritePack: _spritePack,
          onSaved: _handleCreatorSaved,
          onBack: () => setState(() => _mode = _TownEntryMode.room),
          onFrameRendered: widget.onFrameRendered,
        );
      case _TownEntryMode.map:
        return TownMapScreen(
          services: widget.services,
          spritePack: _spritePack,
          roomCache: _effectiveRoomCache,
          onBackToRoom: () => setState(() => _mode = _TownEntryMode.room),
          onTravelCompleted: (buildingId, resolvedPlan) => setState(() {
            _pendingArrivalPlan = resolvedPlan;
            _mode = _TownEntryMode.room;
          }),
          onFrameRendered: widget.onFrameRendered,
        );
      case _TownEntryMode.room:
        if (widget.services.townEngine != null &&
            widget.services.townPack != null) {
          return TownRoomScreen(
            key: TownEntryScreen.homeScreenKey,
            services: widget.services,
            spritePack: _spritePack,
            roomCache: _effectiveRoomCache,
            initialQuietMode: _quietModeOverride,
            onQuietModeChanged: (enabled) => _quietModeOverride = enabled,
            onOpenCloset: () =>
                setState(() => _mode = _TownEntryMode.editCreator),
            onOpenMap: () => setState(() => _mode = _TownEntryMode.map),
            initialArrivalPlan: _pendingArrivalPlan,
            onArrivalPlanHandled: () => _pendingArrivalPlan = null,
            onFrameRendered: widget.onFrameRendered,
          );
        }
        return ColoredBox(
          key: TownEntryScreen.homeScreenKey,
          color: NocheColors.ground,
          child: SafeArea(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 64,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 16,
                      ),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          TownWording.homeTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NocheType.pageTitle.copyWith(
                            color: NocheColors.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      16,
                      0,
                      16,
                      16,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        CharacterPreviewStage(
                          appearance: _appearance,
                          direction: CreatorDirection.front,
                          pose: CreatorPose.idle,
                          spritePack: _spritePack,
                          showControls: false,
                          reduceMotion: widget.services.reduceMotion,
                          onFrameRendered: widget.onFrameRendered,
                        ),
                        const SizedBox(height: 16),
                        NocheCard(
                          key: TownEntryScreen.closetButtonKey,
                          semanticLabel:
                              '${TownWording.closetButton}. ${TownWording.closetSubtitle}',
                          onPressed: () => setState(
                            () => _mode = _TownEntryMode.editCreator,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: NocheSize.touch,
                                height: NocheSize.touch,
                                alignment: AlignmentDirectional.center,
                                decoration: const BoxDecoration(
                                  color: NocheColors.chip,
                                  shape: BoxShape.circle,
                                ),
                                child: const NocheIcon(
                                  TownIcons.body,
                                  size: 22,
                                  color: NocheColors.text,
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      TownWording.closetButton,
                                      style: NocheType.rowTitle.copyWith(
                                        color: NocheColors.text,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      TownWording.closetSubtitle,
                                      style: NocheType.bodySmall.copyWith(
                                        color: NocheColors.label,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
    }
  }
}
