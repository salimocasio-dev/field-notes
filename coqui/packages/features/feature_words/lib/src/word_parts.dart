/// Small pieces the add sheet, the word sheet and the notice share: the text
/// field, the speaker disc, the tag, the stage dots, the underlined text
/// button, the word's picture.
library;

import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_words/src/clip_loop.dart';
import 'package:feature_words/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// The colour of a thing that went in: the check discs and ticks.
const Color addedGood = NocheColors.right;

/// The course's text direction.
TextDirection courseDirection(Language lang) =>
    lang.direction == LanguageDirection.rtl
    ? TextDirection.rtl
    : TextDirection.ltr;

/// The text field of the sheets: 56 high, radius 16, a `bar` ring that turns
/// `text` when focused (`.inp` of the boards).
class NocheField extends StatelessWidget {
  const NocheField({
    super.key,
    required this.controller,
    this.focusNode,
    this.hint,
    this.textDirection,
    this.locale,
    this.script = 'Latn',
    this.onChanged,
    this.onSubmitted,
    this.textInputAction = TextInputAction.done,
    required this.semanticLabel,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String? hint;

  /// Null: the text direction around it.
  final TextDirection? textDirection;
  final Locale? locale;
  final String script;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction textInputAction;

  /// The visible label above the field, which names it for a screen reader.
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final text = NocheType.forScript(NocheType.bodyLarge, script).copyWith(
      color: NocheColors.text,
      textBaseline: TextBaseline.alphabetic,
      locale: locale,
    );
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(NocheSize.tileRadius),
      borderSide: const BorderSide(color: NocheColors.bar, width: 1),
    );
    final focusedBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(NocheSize.tileRadius),
      borderSide: const BorderSide(color: NocheColors.text, width: 1.5),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: NocheSize.primaryHeight),
      child: Material(
        type: MaterialType.transparency,
        child: Semantics(
          label: semanticLabel,
          child: TextField(
            controller: controller,
            focusNode: focusNode,
            style: text,
            cursorColor: NocheColors.next,
            textDirection: textDirection,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.none,
            textInputAction: textInputAction,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            decoration: InputDecoration(
              isDense: true,
              hintText: hint,
              hintStyle: text.copyWith(color: NocheColors.label),
              filled: true,
              fillColor: NocheColors.ground,
              hoverColor: Colors.transparent,
              focusColor: Colors.transparent,
              contentPadding: const EdgeInsetsDirectional.symmetric(
                horizontal: 16,
                vertical: 18,
              ),
              border: border,
              enabledBorder: border,
              focusedBorder: focusedBorder,
            ),
          ),
        ),
      ),
    );
  }
}

/// A small label above a field (`.fl` of the boards).
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    // The field it labels carries this text as its name.
    child: Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 8),
      child: Text(
        text,
        style: NocheType.body.copyWith(
          color: NocheColors.text,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

/// A line of small grey text (`.b14` of the boards).
class NoteText extends StatelessWidget {
  const NoteText(this.text, {super.key, this.strong = false});

  final String text;

  /// Semibold in the text colour (the line that says when a word comes back).
  final bool strong;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: strong
        ? NocheType.bodyLarge.copyWith(
            color: NocheColors.text,
            fontWeight: FontWeight.w600,
          )
        : NocheType.body.copyWith(color: NocheColors.label),
  );
}

/// A rounded tag: "In the course", "You added this".
class WordTag extends StatelessWidget {
  const WordTag(this.label, {super.key, this.color, this.icon});

  final String label;

  /// Null: the label grey.
  final Color? color;
  final NocheIconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = color ?? NocheColors.label;
    return Container(
      constraints: const BoxConstraints(minHeight: 24),
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        border: Border.all(color: color ?? NocheColors.line),
        borderRadius: BorderRadius.circular(NocheSize.pill / 2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            NocheIcon(icon!, size: 16, color: c),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              style: NocheType.labelStrong.copyWith(color: c, letterSpacing: 0),
            ),
          ),
        ],
      ),
    );
  }
}

/// A game's name as a chip (`.gchip` of the boards): a pill that wraps its
/// text when it must, so a large text size never overflows.
class GameChip extends StatelessWidget {
  const GameChip(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: NocheSize.chipHeight),
    padding: const EdgeInsetsDirectional.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: NocheColors.chip,
      borderRadius: BorderRadius.circular(NocheSize.chipRadius),
    ),
    child: Text(
      label,
      style: NocheType.button.copyWith(color: NocheColors.text, height: 1.2),
    ),
  );
}

/// The speaker disc of a word's own sound: a touch plays it, a second touch
/// stops it. Hidden when the clip cannot be made ready.
class SpeakerButton extends StatelessWidget {
  const SpeakerButton({
    super.key,
    required this.clipId,
    required this.loop,
    this.semanticLabel = WordsWording.hearWord,
  });

  final String clipId;
  final ClipLoop loop;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: loop.ready(clipId),
      builder: (context, snap) {
        if (snap.data == false) return const SizedBox.shrink();
        return ListenableBuilder(
          listenable: loop,
          builder: (context, _) {
            final playing = loop.playing == clipId;
            return Pressable(
              key: ValueKey('speaker:$clipId'),
              disc: true,
              onPressed: () => loop.toggle(clipId),
              semanticLabel: playing ? WordsWording.stopWord : semanticLabel,
              builder: (context, _) => Container(
                width: NocheSize.touch,
                height: NocheSize.touch,
                alignment: AlignmentDirectional.center,
                decoration: BoxDecoration(
                  color: NocheColors.panel,
                  shape: BoxShape.circle,
                  border: Border.all(color: NocheColors.line),
                ),
                child: NocheIcon(
                  playing ? NocheIcons.pause : NocheIcons.speaker,
                  size: 24,
                  color: NocheColors.text,
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// The speaker disc using the phone's own voice when the course has no clip
/// for a word. Hidden when [ClipLoop.canSpeak] is false.
class PhoneVoiceSpeaker extends StatelessWidget {
  const PhoneVoiceSpeaker({
    super.key,
    required this.word,
    required this.locale,
    required this.loop,
  });

  final String word;
  final String locale;
  final ClipLoop loop;

  @override
  Widget build(BuildContext context) {
    if (!loop.canSpeak(locale)) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: loop,
      builder: (context, _) {
        final playing = loop.speaking == word;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Pressable(
              key: ValueKey('phone-voice-speaker:$word'),
              disc: true,
              onPressed: () => loop.toggleSpeak(word, locale: locale),
              semanticLabel: playing
                  ? WordsWording.stopWord
                  : WordsWording.hearWordPhoneVoice,
              builder: (context, _) => Container(
                width: NocheSize.touch,
                height: NocheSize.touch,
                alignment: AlignmentDirectional.center,
                decoration: BoxDecoration(
                  color: NocheColors.panel,
                  shape: BoxShape.circle,
                  border: Border.all(color: NocheColors.line),
                ),
                child: NocheIcon(
                  playing ? NocheIcons.pause : NocheIcons.speaker,
                  size: 24,
                  color: NocheColors.text,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                WordsWording.phoneVoice,
                textAlign: TextAlign.center,
                style: NocheType.tabLabel.copyWith(
                  fontWeight: FontWeight.w500,
                  height: 14 / 12,
                  color: NocheColors.label,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// An underlined text button, at least 48 high.
class TextAction extends StatelessWidget {
  const TextAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.locale,
  });

  final String label;
  final VoidCallback onPressed;
  final Locale? locale;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onPressed: onPressed,
      semanticLabel: label,
      builder: (context, pressed) => Container(
        constraints: const BoxConstraints(
          minHeight: NocheSize.touch,
          minWidth: NocheSize.touch,
        ),
        alignment: AlignmentDirectional.center,
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 4),
        child: Text(
          label,
          textAlign: TextAlign.center,
          locale: locale,
          style: NocheType.buttonStrong.copyWith(
            color: NocheColors.text,
            decoration: TextDecoration.underline,
            decorationColor: NocheColors.text,
          ),
        ),
      ),
    );
  }
}

/// `max` dots, `stage` of them filled, with a label for a screen reader.
class StageDots extends StatelessWidget {
  const StageDots({
    super.key,
    required this.skill,
    required this.stage,
    required this.max,
  });

  /// "Ear" or "Mouth".
  final String skill;
  final int stage;
  final int max;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: WordsWording.stageSemantic(skill, stage, max),
      readOnly: true,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < max; i++)
              Padding(
                padding: EdgeInsetsDirectional.only(start: i == 0 ? 0 : 6),
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < stage ? NocheColors.text : null,
                    border: Border.all(
                      color: i < stage ? NocheColors.text : NocheColors.bar,
                      width: 2,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Turns a word picture path (`word_assets/<slug>.png`) into the address of
/// the file.
typedef WordImageUrl = String Function(String path);

/// Turns an address into the picture to load.
typedef WordImageProvider = ImageProvider Function(String url);

/// `libros/` + the path + `?v=39`, matching `ReviewModule` / `CheckModule`.
String defaultWordImageUrl(String path) => 'libros/$path?v=39';

/// The picture at [url], over the network.
ImageProvider networkWordImage(String url) => NetworkImage(url);

/// Validated dedicated `word_assets/<slug>.png` path for [word], or null when
/// the course has no valid dedicated picture for it.
String? wordPicturePathOf(CourseCatalog course, String word) {
  final exact = course.wordPicture(word);
  if (exact != null) return exact.picturePath;
  final key = addedWordKey(word);
  for (final entry in course.wordPictureIndex.entries) {
    if (addedWordKey(entry.word) == key) {
      return entry.picturePath;
    }
  }
  return null;
}

/// The word's dedicated `word_assets/<slug>.png` picture, rendered smoothly
/// and kept LTR so an illustration never mirrors.
class WordPicture extends StatelessWidget {
  const WordPicture({
    super.key,
    required this.path,
    this.imageUrl = defaultWordImageUrl,
    this.imageProvider = networkWordImage,
    this.size = 192,
  });

  final String path;
  final WordImageUrl imageUrl;
  final WordImageProvider imageProvider;
  final double size;

  @override
  Widget build(BuildContext context) {
    final trimmed = path.trim();
    if (!WordPictureEntry.isValidAssetPath(trimmed)) {
      return const SizedBox.shrink();
    }
    final provider = imageProvider(imageUrl(trimmed));
    return ClipRRect(
      borderRadius: BorderRadius.circular(NocheSize.tileRadius),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final side = constraints.hasBoundedWidth
                ? math.min(size, constraints.maxWidth)
                : size;
            return SizedBox.square(
              dimension: side,
              child: ColoredBox(
                color: NocheColors.ground,
                child: Image(
                  image: provider,
                  width: side,
                  height: side,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                  isAntiAlias: true,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
