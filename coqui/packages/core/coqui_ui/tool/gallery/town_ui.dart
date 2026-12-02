/// Town UI gallery page: [TownSignOverlay], [TownQuietReplyBubbles],
/// [TownNeedBadge], [CharacterSwatchBar], and [CharacterPartPicker] rendered on
/// a 390-wide phone column in Latn (LTR) or Arab (RTL).
///
/// Spanish and Arabic strings below are placeholder preview data only, not
/// course data.
library;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef _TownSample = ({
  LanguageDirection direction,
  TextDirection textDirection,
  String script,
  Locale locale,
  String pageTitle,
  String signPrimary,
  String signSecondary,
  List<TownQuietReplyChoice> replies,
  String skinLabel,
  String hairColorLabel,
  String bodyLabel,
  List<(String id, String label)> bodies,
  String hairStyleLabel,
  List<(String id, String label)> hairStyles,
  String gearLabel,
  String gearHint,
  String glassesLabel,
  String capLabel,
  String backpackLabel,
});

// Placeholder words for the preview only; not course data.
const _TownSample _latinSample = (
  direction: LanguageDirection.ltr,
  textDirection: TextDirection.ltr,
  script: 'Latn',
  locale: Locale('es'),
  pageTitle: 'Town UI · LTR',
  signPrimary: 'El colmado',
  signSecondary: 'Pan fresco',
  replies: [
    TownQuietReplyChoice(id: 'a', text: '¡Buenos días!', clipId: 'clip_a'),
    TownQuietReplyChoice(
      id: 'b',
      text: 'Quiero pan fresco, por favor.',
      clipId: 'clip_b',
    ),
    TownQuietReplyChoice(id: 'c', text: '¿Cuánto cuesta?', clipId: 'clip_c'),
  ],
  skinLabel: 'Skin tone',
  hairColorLabel: 'Hair color',
  bodyLabel: 'Outfit',
  bodies: [
    ('tee', 'Tee'),
    ('hoodie', 'Hoodie'),
    ('skirt', 'Skirt'),
    ('work_shirt', 'Work shirt'),
    ('cardigan', 'Cardigan'),
  ],
  hairStyleLabel: 'Hair style',
  hairStyles: [('short', 'Short'), ('wavy', 'Wavy'), ('curly', 'Curly')],
  gearLabel: 'Gear',
  gearHint: 'Pick any',
  glassesLabel: 'Glasses',
  capLabel: 'Cap',
  backpackLabel: 'Backpack',
);

// NOT CHECKED BY AN ARABIC SPEAKER. Placeholder words for the preview only; not
// course data.
const _TownSample _arabicSample = (
  direction: LanguageDirection.rtl,
  textDirection: TextDirection.rtl,
  script: 'Arab',
  locale: Locale('ar'),
  pageTitle: 'Town UI · RTL',
  signPrimary: 'البقالة',
  signSecondary: 'خبز طازج',
  replies: [
    TownQuietReplyChoice(id: 'a', text: 'صباح الخير!', clipId: 'clip_a'),
    TownQuietReplyChoice(
      id: 'b',
      text: 'أريد خبزاً طازجاً من فضلك.',
      clipId: 'clip_b',
    ),
    TownQuietReplyChoice(id: 'c', text: 'بكم هذا؟', clipId: 'clip_c'),
  ],
  skinLabel: 'لون البشرة',
  hairColorLabel: 'لون الشعر',
  bodyLabel: 'الملابس',
  bodies: [
    ('tee', 'قميص'),
    ('hoodie', 'سترة'),
    ('skirt', 'تنورة'),
    ('work_shirt', 'قميص عمل'),
    ('cardigan', 'كارديغان'),
  ],
  hairStyleLabel: 'التسريحة',
  hairStyles: [('short', 'قصير'), ('wavy', 'مموّج'), ('curly', 'مجعد')],
  gearLabel: 'الإكسسوارات',
  gearHint: 'اختر ما تشاء',
  glassesLabel: 'نظارات',
  capLabel: 'قبعة',
  backpackLabel: 'حقيبة',
);

/// Phone-sized showcase of every Town UI component in Latn (LTR) or Arab (RTL).
class TownUiGalleryPage extends StatefulWidget {
  const TownUiGalleryPage({
    super.key,
    required this.rtl,
    this.scrollable = true,
  });

  final bool rtl;
  final bool scrollable;

  @override
  State<TownUiGalleryPage> createState() => _TownUiGalleryPageState();
}

class _TownUiGalleryPageState extends State<TownUiGalleryPage> {
  String _skinToneId = TownCharacterSwatches.skinTones[2].id;
  String _hairColorId = TownCharacterSwatches.hairColors[0].id;
  String _bodyId = 'tee';
  String _hairStyleId = 'wavy';
  final Set<String> _gearIds = {'glasses'};
  NeedArea _selectedNeed = NeedArea.hungry;

  _TownSample get _sample => widget.rtl ? _arabicSample : _latinSample;

  Widget _caption(String text) => Text(
    text,
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.start,
    style: NocheType.label.copyWith(color: NocheColors.label),
  );

  @override
  Widget build(BuildContext context) {
    final s = _sample;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          s.pageTitle,
          textDirection: TextDirection.ltr,
          style: NocheType.pageTitle.copyWith(color: NocheColors.text),
        ),
        const SizedBox(height: 16),

        _caption('TOWN SIGN OVERLAY · 216x120 SCENE'),
        const SizedBox(height: 8),
        AspectRatio(
          aspectRatio: 216 / 120,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: NocheColors.lessonGround,
              border: Border.all(color: NocheColors.line),
              borderRadius: BorderRadius.circular(NocheSize.tileRadius),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(NocheSize.tileRadius),
              child: TownSignOverlay(
                sceneWidth: 216,
                sceneHeight: 120,
                languageDirection: s.direction,
                script: s.script,
                locale: s.locale,
                signs: [
                  TownSignPlacement(
                    id: 'main_sign',
                    text: s.signPrimary,
                    x: 24,
                    y: 16,
                    w: 112,
                    h: 28,
                  ),
                  TownSignPlacement(
                    id: 'sub_sign',
                    text: s.signSecondary,
                    x: 118,
                    y: 64,
                    w: 82,
                    h: 24,
                    surfaceColor: NocheColors.chip,
                  ),
                ],
                child: const CustomPaint(painter: _StorefrontScenePainter()),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),

        _caption('TOWN QUIET REPLY BUBBLES · 2-STEP'),
        const SizedBox(height: 8),
        TownQuietReplyBubbles(
          choices: s.replies,
          initialPreviewedId: 'b',
          playingId: 'b',
          languageDirection: s.direction,
          script: s.script,
          locale: s.locale,
          onPreview: (_) {},
          onConfirm: (_) {},
        ),
        const SizedBox(height: 20),

        _caption('TOWN NEED BADGES · 5 AREAS'),
        const SizedBox(height: 8),
        DecoratedBox(
          decoration: BoxDecoration(
            color: NocheColors.panel,
            border: Border.all(color: NocheColors.line),
            borderRadius: BorderRadius.circular(NocheSize.tileRadius),
          ),
          child: Padding(
            padding: const EdgeInsetsDirectional.all(12),
            child: Wrap(
              spacing: NocheSize.grid,
              runSpacing: NocheSize.grid,
              alignment: WrapAlignment.spaceEvenly,
              children: [
                for (final (area, severity) in const [
                  (NeedArea.hungry, NeedSeverity.high),
                  (NeedArea.tired, NeedSeverity.medium),
                  (NeedArea.messyHome, NeedSeverity.low),
                  (NeedArea.bills, NeedSeverity.high),
                  (NeedArea.lonely, NeedSeverity.medium),
                ])
                  TownNeedBadge(
                    area: area,
                    severity: severity,
                    selected: _selectedNeed == area,
                    onPressed: () => setState(() => _selectedNeed = area),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),

        _caption('TOWN CHARACTER PICKERS'),
        const SizedBox(height: 8),
        CharacterSwatchBar(
          label: s.skinLabel,
          options: TownCharacterSwatches.skinTones,
          selectedId: _skinToneId,
          script: s.script,
          languageDirection: s.direction,
          locale: s.locale,
          showPanel: false,
          onSelected: (id) => setState(() => _skinToneId = id),
        ),
        const SizedBox(height: 12),
        CharacterSwatchBar(
          label: s.hairColorLabel,
          options: TownCharacterSwatches.hairColors,
          selectedId: _hairColorId,
          script: s.script,
          languageDirection: s.direction,
          locale: s.locale,
          onSelected: (id) => setState(() => _hairColorId = id),
        ),
        const SizedBox(height: 12),
        CharacterPartPicker(
          label: s.bodyLabel,
          category: CharacterPartCategory.body,
          selectedId: _bodyId,
          script: s.script,
          languageDirection: s.direction,
          locale: s.locale,
          scrollableRow: true,
          options: [
            for (final (id, label) in s.bodies)
              CharacterPartOption(id: id, label: label, icon: TownIcons.body),
          ],
          onSelected: (id) => setState(() => _bodyId = id),
        ),
        const SizedBox(height: 12),
        CharacterPartPicker(
          label: s.hairStyleLabel,
          category: CharacterPartCategory.hairStyle,
          selectedId: _hairStyleId,
          script: s.script,
          languageDirection: s.direction,
          locale: s.locale,
          options: [
            for (final (id, label) in s.hairStyles)
              CharacterPartOption(
                id: id,
                label: label,
                icon: TownIcons.hairStyle,
              ),
          ],
          onSelected: (id) => setState(() => _hairStyleId = id),
        ),
        const SizedBox(height: 12),
        CharacterPartPicker.multi(
          label: s.gearLabel,
          hint: s.gearHint,
          category: CharacterPartCategory.gear,
          selectedIds: _gearIds,
          script: s.script,
          languageDirection: s.direction,
          locale: s.locale,
          scrollableRow: true,
          options: [
            CharacterPartOption(
              id: 'glasses',
              label: s.glassesLabel,
              icon: TownIcons.glasses,
            ),
            CharacterPartOption(
              id: 'cap',
              label: s.capLabel,
              icon: TownIcons.cap,
            ),
            CharacterPartOption(
              id: 'backpack',
              label: s.backpackLabel,
              icon: TownIcons.backpack,
            ),
          ],
          onToggled: (id) => setState(() {
            if (_gearIds.contains(id)) {
              _gearIds.remove(id);
            } else {
              _gearIds.add(id);
            }
          }),
        ),
      ],
    );

    final body = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(24, 16, 24, 24),
      child: content,
    );

    return Directionality(
      textDirection: s.textDirection,
      child: ColoredBox(
        color: NocheColors.ground,
        child: widget.scrollable
            ? SafeArea(child: SingleChildScrollView(child: body))
            : body,
      ),
    );
  }
}

class _StorefrontScenePainter extends CustomPainter {
  const _StorefrontScenePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final wallPaint = Paint()..color = NocheColors.panel;
    final roofPaint = Paint()..color = NocheColors.chip;
    final trimPaint = Paint()..color = NocheColors.line;
    final doorPaint = Paint()..color = NocheColors.bar;

    // Stylized 216x120 storefront blocks matching Noche scene palette.
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.78, size.width, size.height * 0.22),
      roofPaint,
    );
    canvas.drawRect(
      Rect.fromLTWH(
        size.width * 0.08,
        size.height * 0.10,
        size.width * 0.84,
        size.height * 0.68,
      ),
      wallPaint,
    );
    canvas.drawRect(
      Rect.fromLTWH(
        size.width * 0.06,
        size.height * 0.06,
        size.width * 0.88,
        size.height * 0.12,
      ),
      trimPaint,
    );
    canvas.drawRect(
      Rect.fromLTWH(
        size.width * 0.16,
        size.height * 0.44,
        size.width * 0.18,
        size.height * 0.34,
      ),
      doorPaint,
    );
    canvas.drawRect(
      Rect.fromLTWH(
        size.width * 0.44,
        size.height * 0.46,
        size.width * 0.38,
        size.height * 0.22,
      ),
      roofPaint,
    );
  }

  @override
  bool shouldRepaint(_StorefrontScenePainter oldDelegate) => false;
}
