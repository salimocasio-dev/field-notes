/// A stand-in for a picture in the gallery and the tests: draws `0xAABBGGRR`
/// pixels at a whole-number scale with smooth filtering.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

class GalleryPicture extends StatefulWidget {
  const GalleryPicture({
    super.key,
    required this.pixels,
    required this.width,
    required this.height,
  });

  final Uint32List pixels;
  final int width;
  final int height;

  @override
  State<GalleryPicture> createState() => _GalleryPictureState();
}

class _GalleryPictureState extends State<GalleryPicture> {
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  @override
  void didUpdateWidget(GalleryPicture old) {
    super.didUpdateWidget(old);
    if (!identical(old.pixels, widget.pixels) ||
        old.width != widget.width ||
        old.height != widget.height) {
      _decode();
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  void _decode() {
    final w = widget.width;
    final h = widget.height;
    final src = widget.pixels;
    final bytes = Uint8List.fromList(
      src.buffer.asUint8List(src.offsetInBytes, w * h * 4),
    );
    ui.decodeImageFromPixels(bytes, w, h, ui.PixelFormat.rgba8888, (image) {
      if (!mounted) {
        image.dispose();
        return;
      }
      setState(() {
        _image?.dispose();
        _image = image;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final avail = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : widget.width.toDouble();
        final scale = (avail * dpr / widget.width + 1e-6).floor().clamp(
          1,
          1 << 20,
        );
        return SizedBox(
          width: widget.width * scale / dpr,
          height: widget.height * scale / dpr,
          child: RawImage(
            image: _image,
            fit: BoxFit.fill,
            filterQuality: FilterQuality.medium,
          ),
        );
      },
    );
  }
}
