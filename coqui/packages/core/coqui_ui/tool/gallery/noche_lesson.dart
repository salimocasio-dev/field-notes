/// Noche lesson gallery page: the lesson frame (with its dashes, close and
/// sound buttons and caption), the picture choice, every tile and badge, the
/// tile tray, the streak chip, the round speaker and the touch sign, each in
/// each state, in Spanish (left to right) and Arabic (right to left).
///
/// Nothing here animates (`still` everywhere, the pictures are stand-ins), so a
/// picture of the page is the same on every run.
library;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'gallery_picture.dart';
import 'language_samples.dart';
import 'sample_art.dart';

typedef _Words = ({String a, String b, String c, String d, String caption});

// Placeholder words for the preview only; not course data.
const _Words _spanishWords = (
  a: 'casa',
  b: 'puerta',
  c: 'libro',
  d: 'agua',
  caption: '¿Cuál es la casa?',
);

// NOT CHECKED BY AN ARABIC SPEAKER. Placeholder words for the preview only; not
// course data.
const _Words _arabicWords = (
  a: 'بيت',
  b: 'باب',
  c: 'كتاب',
  d: 'ماء',
  caption: 'أين البيت؟',
);

/// Phone-sized preview of every promoted Noche lesson and game piece, Spanish
/// or, when [rtl], Arabic.
class NocheLessonGalleryPage extends StatelessWidget {
  const NocheLessonGalleryPage({
    super.key,
    required this.rtl,
    this.scrollable = true,
  });

  final bool rtl;

  /// When `false` the sections lay out unclipped in one column (for a full-page
  /// picture).
  final bool scrollable;

  LanguageSample get _language => rtl ? nocheDevArabicSample : spanishSample;
  _Words get _words => rtl ? _arabicWords : _spanishWords;

  Widget _caption(String text) => Padding(
    padding: const EdgeInsetsDirectional.only(top: 24, bottom: 8),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Text(
        text,
        textDirection: TextDirection.ltr,
        style: NocheType.label.copyWith(color: NocheColors.label),
      ),
    ),
  );

  Widget _picture(int variant, {double width = 72, double height = 80}) =>
      SizedBox(
        width: width,
        height: height,
        child: GalleryPicture(
          pixels: sampleScene(width.round(), height.round(), variant: variant),
          width: width.round(),
          height: height.round(),
        ),
      );

  Widget _choice(
    int variant, {
    ChoiceRing ring = ChoiceRing.none,
    ChoiceDim dim = ChoiceDim.none,
    bool check = false,
    bool cross = false,
    bool inside = false,
  }) => NochePictureChoice(
    ring: ring,
    dim: dim,
    check: check,
    cross: cross,
    inside: inside,
    onTap: () {},
    semanticLabel: _words.a,
    child: _picture(variant),
  );

  Widget _tile(
    String word, {
    VoidCallback? onSpeaker,
    TileLook look = TileLook.normal,
    ChoiceRing ring = ChoiceRing.none,
    bool check = false,
    bool cross = false,
    int? number,
    bool sign = false,
  }) => NocheWordTile(
    word: word,
    textDirection: _language.textDirection,
    script: _language.script,
    locale: _language.locale,
    onTap: () {},
    onSpeaker: onSpeaker,
    look: look,
    ring: ring,
    check: check,
    cross: cross,
    number: number,
    sign: sign,
    still: true,
  );

  Widget _frame({
    required List<DashMark> marks,
    required int current,
    bool muted = false,
    bool speaking = false,
    bool dense = false,
  }) => SizedBox(
    height: 340,
    child: NocheLessonFrame(
      onClose: () {},
      onSound: () {},
      muted: muted,
      speaking: speaking,
      textDirection: _language.textDirection,
      script: _language.script,
      locale: _language.locale,
      caption: _words.caption,
      progress: NocheReviewDashes(
        segments: marks.length,
        marks: marks,
        current: current,
        dense: dense,
      ),
      picture: _picture(0, width: 96, height: 106),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(24, 8, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _caption('FRAME · dashes none, right, wrong, skipped, current'),
          _frame(
            marks: const [
              DashMark.right,
              DashMark.wrong,
              DashMark.skipped,
              DashMark.right,
              DashMark.none,
              DashMark.none,
            ],
            current: 4,
            speaking: true,
          ),
          _caption('FRAME · sound muted, dense dashes'),
          _frame(
            marks: const [
              DashMark.right,
              DashMark.right,
              DashMark.none,
              DashMark.none,
              DashMark.none,
              DashMark.none,
              DashMark.none,
              DashMark.none,
              DashMark.none,
              DashMark.none,
            ],
            current: 2,
            muted: true,
            dense: true,
          ),
          _caption('CLOSE · SOUND · SOUND MUTED'),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              NocheLessonCloseButton(onPressed: () {}),
              const SizedBox(width: 16),
              NocheLessonSoundButton(onPressed: () {}),
              const SizedBox(width: 16),
              NocheLessonSoundButton(onPressed: () {}, muted: true),
            ],
          ),
          _caption('PICTURE CHOICE · none, right, wrong, selected'),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _choice(0),
              _choice(1, ring: ChoiceRing.right),
              _choice(2, ring: ChoiceRing.wrong),
              _choice(3, ring: ChoiceRing.selected),
            ],
          ),
          _caption('PICTURE CHOICE · check, cross, unchosen, inside'),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _choice(0, ring: ChoiceRing.right, check: true),
              _choice(1, ring: ChoiceRing.wrong, cross: true),
              _choice(2, dim: ChoiceDim.unchosen),
              _choice(3, ring: ChoiceRing.right, inside: true),
            ],
          ),
          _caption('BADGES · check, wrong, number'),
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              NocheCheckBadge(),
              SizedBox(width: 24),
              NocheWrongBadge(),
              SizedBox(width: 24),
              NocheNumberBadge(number: 1),
              SizedBox(width: 24),
              NocheNumberBadge(number: 2),
            ],
          ),
          _caption('TOUCH SIGN'),
          const Center(child: NocheTouchSign(still: true)),
          _caption('WORD TILE · plain, speaker, sign'),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 16,
            runSpacing: 20,
            children: [
              _tile(_words.a),
              _tile(_words.b, onSpeaker: () {}),
              _tile(_words.c, sign: true),
            ],
          ),
          _caption('WORD TILE · check, cross, number, empty'),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 16,
            runSpacing: 20,
            children: [
              _tile(_words.a, ring: ChoiceRing.right, check: true),
              _tile(_words.b, ring: ChoiceRing.wrong, cross: true),
              _tile(_words.c, ring: ChoiceRing.right, check: true, number: 2),
              _tile(_words.d, look: TileLook.empty),
            ],
          ),
          _caption('SPEAKER TILE · plain, playing, right'),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 16,
            runSpacing: 20,
            children: [
              NocheSpeakerTile(onTap: () {}, still: true),
              NocheSpeakerTile(onTap: () {}, playing: true, still: true),
              NocheSpeakerTile(
                onTap: () {},
                ring: ChoiceRing.right,
                check: true,
                number: 1,
                still: true,
              ),
            ],
          ),
          _caption('TILE TRAY · word bank, answer line'),
          NocheTileTray(
            children: [
              _tile(_words.a),
              _tile(_words.b),
              _tile(_words.c),
              _tile(_words.d, look: TileLook.empty),
            ],
          ),
          const SizedBox(height: 16),
          NocheTileTray(
            line: true,
            lineRows: 2,
            children: [_tile(_words.a), _tile(_words.b)],
          ),
          _caption('STREAK CHIP · 5 in a row, reserved place'),
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              NocheStreakChip(count: 5),
              NocheStreakChip(count: 1, reserve: true),
            ],
          ),
          _caption('ROUND SPEAKER · idle, playing'),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              NocheRoundSpeaker(onTap: () {}, still: true),
              NocheRoundSpeaker(onTap: () {}, playing: true, still: true),
            ],
          ),
        ],
      ),
    );
    return Directionality(
      textDirection: _language.textDirection,
      child: ColoredBox(
        color: NocheColors.lessonGround,
        child: scrollable
            ? SafeArea(child: SingleChildScrollView(child: content))
            : content,
      ),
    );
  }
}
