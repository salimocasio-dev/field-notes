import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart'
    show spritePixelHash;
import 'package:feature_town/src/town_sprite.dart';
import 'package:material_ui/material_ui.dart';

/// Smooth GPU widget displaying a [Sprite] (`0xAABBGGRR` RGBA pixels) via
/// `ui.decodeImageFromPixels` and [RawImage] with medium filtering and AA.
class TownSpriteImage extends StatefulWidget {
  const TownSpriteImage({
    super.key,
    required this.sprite,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.semanticLabel,
  });

  final Sprite sprite;
  final double? width;
  final double? height;
  final BoxFit fit;
  final String? semanticLabel;

  @override
  State<TownSpriteImage> createState() => _TownSpriteImageState();
}

class _TownSpriteImageState extends State<TownSpriteImage> {
  ui.Image? _image;
  String? _decodedKey;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _decodeSprite();
  }

  @override
  void didUpdateWidget(TownSpriteImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextKey = spritePixelHash(widget.sprite);
    if (nextKey != _decodedKey) {
      _decodeSprite();
    }
  }

  @override
  void dispose() {
    _generation++;
    _image?.dispose();
    _image = null;
    super.dispose();
  }

  void _deferDispose(ui.Image? oldImage) {
    if (oldImage == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      oldImage.dispose();
    });
  }

  void _decodeSprite() {
    final s = widget.sprite;
    final key = spritePixelHash(s);
    _decodedKey = key;
    final gen = ++_generation;

    if (s.w <= 0 || s.h <= 0 || s.px.length < s.w * s.h) {
      final prev = _image;
      _image = null;
      _deferDispose(prev);
      return;
    }

    final bytes = Uint8List.fromList(
      Uint8List.view(s.px.buffer, s.px.offsetInBytes, s.w * s.h * 4),
    );
    ui.decodeImageFromPixels(bytes, s.w, s.h, ui.PixelFormat.rgba8888, (
      ui.Image img,
    ) {
      if (!mounted || gen != _generation) {
        img.dispose();
        return;
      }
      final prev = _image;
      setState(() => _image = img);
      _deferDispose(prev);
    });
  }

  @override
  Widget build(BuildContext context) {
    final Widget child = _image == null
        ? SizedBox(width: widget.width, height: widget.height)
        : RawImage(
            image: _image,
            width: widget.width,
            height: widget.height,
            fit: widget.fit,
            filterQuality: FilterQuality.medium,
            isAntiAlias: true,
          );
    final label = widget.semanticLabel;
    if (label == null || label.isEmpty) return child;
    return Semantics(image: true, label: label, child: child);
  }
}
