import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Turns a book page's `img` (`img/<file>`) into the address of the file.
typedef BookImageUrl = String Function(String path);

/// Turns an address into the picture to load.
typedef BookImageProvider = ImageProvider Function(String url);

/// app.html:305 (`BV`): `libros/` + the path + `?v=39`, the old site's relative address.
String defaultBookImageUrl(String path) => 'libros/$path?v=39';

/// The picture at [url], over the network.
ImageProvider networkBookImage(String url) => NetworkImage(url);

/// Displays the first decoded frame within a fixed logical [size].
class BookImage extends StatefulWidget {
  const BookImage({
    super.key,
    required this.provider,
    required this.size,
    this.onResolved,
    this.showImage = true,
  });

  final ImageProvider provider;
  final Size size;
  final ValueChanged<bool>? onResolved;

  /// Whether to paint the decoded frame. Loading and resolution still run.
  final bool showImage;

  @override
  State<BookImage> createState() => _BookImageState();
}

class _BookImageState extends State<BookImage> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ui.Image? _image;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(BookImage old) {
    super.didUpdateWidget(old);
    if (old.provider != widget.provider) {
      _forget();
      _resolve();
    }
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  void _forget() {
    _token++;
    final l = _listener;
    if (l != null) _stream?.removeListener(l);
    _stream = null;
    _listener = null;
    _image?.dispose();
    _image = null;
  }

  void _resolve() {
    final token = ++_token;
    try {
      final stream = widget.provider.resolve(ImageConfiguration.empty);
      final listener = ImageStreamListener(
        (info, sync) => _got(info.image, token),
        onError: (error, stack) {
          if (mounted && token == _token && _image == null) {
            widget.onResolved?.call(false);
          }
        },
      );
      _stream = stream;
      _listener = listener;
      stream.addListener(listener);
    } catch (_) {
      widget.onResolved?.call(false);
    }
  }

  void _got(ui.Image image, int token) {
    if (!mounted || token != _token || _image != null) {
      image.dispose();
      return;
    }
    setState(() => _image = image);
    widget.onResolved?.call(true);
  }

  @override
  Widget build(BuildContext context) {
    final image = widget.showImage ? _image : null;
    return ExcludeSemantics(
      child: SizedBox.fromSize(
        size: widget.size,
        child: image == null
            ? null
            : RawImage(
                image: image,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
                isAntiAlias: true,
              ),
      ),
    );
  }
}
