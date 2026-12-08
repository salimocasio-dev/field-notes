/// A stand-in for a pixel picture in the gallery and the tests: draws
/// `0xAABBGGRR` pixels on whole device pixels, and keeps a [Pressable] around
/// it from scaling (it attaches to [PressScaleLock], as the real picture does).
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coqui_ui/coqui_ui.dart';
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
  PressScaleLock? _lock;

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
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = PressScaleLock.maybeOf(context);
    if (next?.owner != _lock?.owner) {
      _lock?.detach();
      _lock = next;
      _lock?.attach();
    }
  }

  @override
  void dispose() {
    _lock?.detach();
    _lock = null;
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
            filterQuality: FilterQuality.none,
          ),
        );
      },
    );
  }
}
