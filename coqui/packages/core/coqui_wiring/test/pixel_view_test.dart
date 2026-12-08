import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coqui_ui/coqui_ui.dart'
    show NocheMotion, Pressable, PressScaleLock;
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:coqui_wiring/src/pixel_view.dart' show RenderPixelView;
import 'package:flutter/gestures.dart' show kPressTimeout;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 0xAABBGGRR
const red = 0xFF0000FF;
const green = 0xFF00FF00;
const blue = 0xFFFF0000;
const yellow = 0xFF00FFFF;

Uint32List _picture(int w, int h, int Function(int x, int y) at) {
  final p = Uint32List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      p[y * w + x] = at(x, y);
    }
  }
  return p;
}

/// Waits until the [PixelView] on screen is drawing a picture, and returns it. With [than], a picture
/// other than that one: the new upload of a changed or ticked view.
///
/// The picture is made by the engine, off the test's fake clock (`ui.decodeImageFromPixels`), and how long
/// that takes depends on the load of the machine. So nothing here waits for a set time: each round gives
/// the event loop a short real turn, pumps one frame, and looks. It stops the moment the picture is there,
/// or after [maxPumps] rounds (more than 20 s) with a message that says what never arrived.
Future<ui.Image> _waitForPicture(
  WidgetTester tester, {
  ui.Image? than,
  int maxPumps = 3000,
}) async {
  for (var round = 0; round < maxPumps; round++) {
    final image = _ro(tester).image;
    if (image != null && !identical(image, than)) return image;
    // A short real yield, so that the engine's decoder gets the machine: a poll, not a wait for a set time.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  fail(
    'the PixelView never drew ${than == null ? 'its first picture' : 'a new picture'} '
    'in $maxPumps pumps (each one a turn of the real event loop and a frame)',
  );
}

/// The boundary's pixels as 0xAABBGGRR values, width x height in device pixels.
Future<({int w, int h, Uint32List px})> _capture(
  WidgetTester tester,
  GlobalKey key,
  double ratio,
) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final result = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: ratio);
    final data = await image.toByteData();
    final bytes = data!.buffer.asUint8List();
    final px = Uint32List(image.width * image.height);
    final view = ByteData.sublistView(bytes);
    for (var i = 0; i < px.length; i++) {
      px[i] = view.getUint32(i * 4, Endian.little);
    }
    final r = (w: image.width, h: image.height, px: px);
    image.dispose();
    return r;
  });
  return result!;
}

RenderPixelView _ro(WidgetTester tester) {
  RenderPixelView? found;
  void visit(Element e) {
    final r = e.renderObject;
    if (r is RenderPixelView) {
      found = r;
      return;
    }
    e.visitChildren(visit);
  }

  visit(tester.element(find.byType(PixelView)));
  return found!;
}

void main() {
  group('pixelViewScale', () {
    test('196 wide in 412 at 2.625 is 5', () {
      expect(
        pixelViewScale(
          availableWidth: 412,
          devicePixelRatio: 2.625,
          width: 196,
        ),
        5,
      );
    });
    test('a hair of floating point noise does not lose a whole step', () {
      expect(
        pixelViewScale(
          availableWidth: 980 / 2.625,
          devicePixelRatio: 2.625,
          width: 196,
        ),
        5,
      );
    });
    test('never below 1', () {
      for (final w in [0.0, 1.0, 50.0, 74.0]) {
        expect(
          pixelViewScale(
            availableWidth: w,
            devicePixelRatio: 2.625,
            width: 196,
          ),
          1,
        );
      }
    });
    test('whole numbers at other ratios', () {
      expect(
        pixelViewScale(availableWidth: 380, devicePixelRatio: 3, width: 196),
        5,
      );
      expect(
        pixelViewScale(availableWidth: 390, devicePixelRatio: 3, width: 196),
        5,
      );
      expect(
        pixelViewScale(availableWidth: 800, devicePixelRatio: 1, width: 196),
        4,
      );
    });
  });

  group('PixelView layout', () {
    testWidgets(
      '196 x 216 in a 412 wide screen at 2.625: 5 device pixels a pixel, '
      '980 x 1080 device pixels',
      (tester) async {
        tester.view.devicePixelRatio = 2.625;
        tester.view.physicalSize = const Size(412 * 2.625, 915 * 2.625);
        addTearDown(tester.view.reset);
        final pixels = Uint32List(196 * 216);
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: PixelView(pixels: pixels, width: 196, height: 216),
            ),
          ),
        );
        final ro = _ro(tester);
        expect(ro.scale, 5);
        expect(ro.deviceSize, const Size(980, 1080));
        final size = tester.getSize(find.byType(PixelView));
        expect(size.width * 2.625, closeTo(980, 1e-6));
        expect(size.height * 2.625, closeTo(1080, 1e-6));
      },
    );

    testWidgets('a narrow box gives scale 1, never 0', (tester) async {
      tester.view.devicePixelRatio = 2.625;
      tester.view.physicalSize = const Size(412 * 2.625, 915 * 2.625);
      addTearDown(tester.view.reset);
      for (final w in [60.0, 40.0, 1.0]) {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: w,
                child: PixelView(
                  pixels: Uint32List(196 * 216),
                  width: 196,
                  height: 216,
                ),
              ),
            ),
          ),
        );
        final ro = _ro(tester);
        expect(ro.scale, 1, reason: 'box $w');
        expect(
          tester.getSize(find.byType(PixelView)).width,
          lessThanOrEqualTo(w),
        );
      }
    });

    testWidgets('with no width limit it takes the picture\'s own width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 2.0;
      tester.view.physicalSize = const Size(800, 600);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: UnconstrainedBox(
            alignment: Alignment.topLeft,
            child: PixelView(pixels: Uint32List(4 * 4), width: 4, height: 4),
          ),
        ),
      );
      final ro = _ro(tester);
      expect(ro.scale, 2);
      expect(_ro(tester).size, const Size(4, 4));
    });
  });

  group('PixelView drawing', () {
    // A 4 x 2 picture: red green / blue yellow, twice over.
    final quad = _picture(
      4,
      2,
      (x, y) => [red, green, blue, yellow][(x ~/ 2) + 2 * (y)],
    );

    testWidgets('blocks of whole device pixels, nothing in between, on a '
        'fractional ratio and a fractional position', (tester) async {
      const ratio = 2.625;
      tester.view.devicePixelRatio = ratio;
      tester.view.physicalSize = const Size(412 * ratio, 915 * ratio);
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      // 4 picture pixels, available 8 logical = 21 device pixels: scale 5.
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0.3, 0.7, 0, 0),
              child: RepaintBoundary(
                key: key,
                child: SizedBox(
                  width: 8,
                  child: PixelView(pixels: quad, width: 4, height: 2),
                ),
              ),
            ),
          ),
        ),
      );
      await _waitForPicture(tester);
      final img = await _capture(tester, key, ratio);
      // The boundary is at a fractional place, so find the drawn block.
      var minX = img.w, minY = img.h, maxX = -1, maxY = -1;
      final colours = <int>{};
      for (var y = 0; y < img.h; y++) {
        for (var x = 0; x < img.w; x++) {
          final c = img.px[y * img.w + x];
          if (c >>> 24 != 0) {
            colours.add(c);
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
          }
        }
      }
      expect(colours, {red, green, blue, yellow}, reason: 'no blended colours');
      // 4 x 2 picture pixels at 5 device pixels each, give or take the
      // boundary's own rounding of its fractional edge (one device pixel).
      final w = maxX - minX + 1;
      final h = maxY - minY + 1;
      expect(w, inInclusiveRange(20, 21));
      expect(h, inInclusiveRange(10, 11));
      // Inside the block, each run of one colour is whole blocks of 5.
      final row = <int>[];
      for (var x = minX; x <= maxX; x++) {
        row.add(img.px[minY * img.w + x]);
      }
      final runs = <int>[];
      var run = 1;
      for (var i = 1; i < row.length; i++) {
        if (row[i] == row[i - 1]) {
          run++;
        } else {
          runs.add(run);
          run = 1;
        }
      }
      runs.add(run);
      expect(runs.every((r) => r >= 5), isTrue, reason: 'runs: $runs');
    });

    testWidgets(
      '196 x 216 in a 412 wide screen at 2.625 is drawn as 980 x 1080 '
      'device pixels, each picture pixel a block of 5, unsmoothed',
      (tester) async {
        const ratio = 2.625;
        tester.view.devicePixelRatio = ratio;
        tester.view.physicalSize = const Size(412 * ratio, 915 * ratio);
        addTearDown(tester.view.reset);
        final key = GlobalKey();
        // A checker of the four colours, so every picture pixel differs from its neighbours.
        final pic = _picture(
          196,
          216,
          (x, y) => [red, green, blue, yellow][(x & 1) + 2 * (y & 1)],
        );
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: key,
                child: SizedBox(
                  width: 412,
                  height: 500,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: PixelView(pixels: pic, width: 196, height: 216),
                  ),
                ),
              ),
            ),
          ),
        );
        await _waitForPicture(tester);
        final img = await _capture(tester, key, ratio);
        var maxX = -1;
        var maxY = -1;
        for (var y = 0; y < img.h; y++) {
          for (var x = 0; x < img.w; x++) {
            final c = img.px[y * img.w + x];
            if (c >>> 24 != 0) {
              if (x > maxX) maxX = x;
              if (y > maxY) maxY = y;
            }
          }
        }
        expect(maxX + 1, 980, reason: 'drawn width in device pixels');
        expect(maxY + 1, 1080, reason: 'drawn height in device pixels');
        var wrong = 0;
        for (var y = 0; y < 1080; y++) {
          for (var x = 0; x < 980; x++) {
            if (img.px[y * img.w + x] != pic[(y ~/ 5) * 196 + (x ~/ 5)]) {
              wrong++;
            }
          }
        }
        expect(
          wrong,
          0,
          reason: 'device pixels that are not their picture pixel',
        );
      },
    );

    testWidgets('exact block edges at a whole ratio', (tester) async {
      tester.view.devicePixelRatio = 2.0;
      tester.view.physicalSize = const Size(400, 400);
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: 10, // 20 device pixels for 4 picture pixels: scale 5
                child: PixelView(pixels: quad, width: 4, height: 2),
              ),
            ),
          ),
        ),
      );
      await _waitForPicture(tester);
      final img = await _capture(tester, key, 2.0);
      expect(img.w, 20);
      expect(img.h, 10);
      for (var y = 0; y < 10; y++) {
        for (var x = 0; x < 20; x++) {
          final px = x ~/ 5;
          final py = y ~/ 5;
          final want = [red, green, blue, yellow][(px ~/ 2) + 2 * py];
          expect(img.px[y * 20 + x], want, reason: 'device pixel ($x, $y)');
        }
      }
    });

    testWidgets('repaints when its repaint fires, and not otherwise', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 2.0;
      tester.view.physicalSize = const Size(400, 400);
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      final tick = ChangeNotifier();
      addTearDown(tick.dispose);
      final pixels = _picture(2, 2, (x, y) => red);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: 2,
                child: PixelView(
                  pixels: pixels,
                  width: 2,
                  height: 2,
                  repaint: tick,
                ),
              ),
            ),
          ),
        ),
      );
      final first = await _waitForPicture(tester);
      final ro = _ro(tester);
      var img = await _capture(tester, key, 2.0);
      expect(img.px.every((c) => c == red), isTrue, reason: 'first picture');

      // The game draws into the list but does not tick: nothing is uploaded, so there is nothing to wait
      // for, and nothing is redrawn.
      pixels.fillRange(0, pixels.length, green);
      final before = ro.paintCount;
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      }
      expect(ro.paintCount, before, reason: 'no tick, no paint');
      expect(ro.image, same(first), reason: 'no tick, no new picture');
      img = await _capture(tester, key, 2.0);
      expect(
        img.px.every((c) => c == red),
        isTrue,
        reason: 'still the old one',
      );

      // The tick: the new pixels are uploaded, and drawn when they arrive.
      tick.notifyListeners();
      final second = await _waitForPicture(tester, than: first);
      expect(ro.paintCount, greaterThan(before), reason: 'the tick repaints');
      img = await _capture(tester, key, 2.0);
      expect(
        img.px.every((c) => c == green),
        isTrue,
        reason: 'the new picture',
      );

      // And then it is still again.
      final after = ro.paintCount;
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      expect(ro.paintCount, after);
      expect(ro.image, same(second));
    });

    testWidgets('a different pixel list is a new picture', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(100, 100);
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      Widget build(Uint32List p) => Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: key,
            child: SizedBox(
              width: 2,
              child: PixelView(pixels: p, width: 2, height: 2),
            ),
          ),
        ),
      );
      await tester.pumpWidget(build(_picture(2, 2, (x, y) => red)));
      final first = await _waitForPicture(tester);
      await tester.pumpWidget(build(_picture(2, 2, (x, y) => blue)));
      await _waitForPicture(tester, than: first);
      final img = await _capture(tester, key, 1.0);
      expect(img.px.every((c) => c == blue), isTrue);
    });
  });

  group('PixelView taps', () {
    testWidgets(
      'onTapPixel returns the picture pixel at the corners and the centre',
      (tester) async {
        tester.view.devicePixelRatio = 2.625;
        tester.view.physicalSize = const Size(412 * 2.625, 915 * 2.625);
        addTearDown(tester.view.reset);
        final taps = <(int, int)>[];
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: PixelView(
                pixels: Uint32List(196 * 216),
                width: 196,
                height: 216,
                onTapPixel: (x, y) => taps.add((x, y)),
              ),
            ),
          ),
        );
        final topLeft = tester.getTopLeft(find.byType(PixelView));
        // One device pixel is 1/2.625 logical; a picture pixel is 5 device pixels.
        Offset dev(double dx, double dy) =>
            topLeft + Offset(dx / 2.625, dy / 2.625);
        await tester.tapAt(dev(0.5, 0.5)); // the first device pixel
        await tester.tapAt(dev(979.5, 1079.5)); // the last device pixel
        await tester.tapAt(dev(979.5, 0.5)); // top right
        await tester.tapAt(dev(0.5, 1079.5)); // bottom left
        await tester.tapAt(dev(490, 540)); // the centre: 98, 108
        await tester.tapAt(dev(4.5, 4.5)); // still pixel 0, 0
        await tester.tapAt(dev(5.5, 5.5)); // 1, 1
        expect(taps, [
          (0, 0),
          (195, 215),
          (195, 0),
          (0, 215),
          (98, 108),
          (0, 0),
          (1, 1),
        ]);
      },
    );

    testWidgets('no onTapPixel: a tap does nothing and nothing breaks', (
      tester,
    ) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: PixelView(pixels: Uint32List(4), width: 2, height: 2),
        ),
      );
      await tester.tap(find.byType(PixelView));
    });
  });

  group('PixelView unmirrored in RTL', () {
    testWidgets(
      'an asymmetric picture draws the same in LTR and RTL and a tap returns physical (x, y)',
      (tester) async {
        const w = 16;
        const h = 8;
        final pixels = _picture(w, h, (x, y) => x < w ~/ 2 ? red : blue);

        Future<({int w, int h, Uint32List px})> render(
          ui.TextDirection dir,
        ) async {
          final key = GlobalKey();
          await tester.pumpWidget(
            Directionality(
              textDirection: dir,
              child: MediaQuery(
                data: const MediaQueryData(
                  size: Size(160, 80),
                  devicePixelRatio: 1,
                ),
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: SizedBox(
                    width: 160,
                    height: 80,
                    child: RepaintBoundary(
                      key: key,
                      child: PixelView(pixels: pixels, width: w, height: h),
                    ),
                  ),
                ),
              ),
            ),
          );
          await _waitForPicture(tester);
          await tester.pump();
          return _capture(tester, key, 1);
        }

        final ltr = await render(ui.TextDirection.ltr);
        final rtl = await render(ui.TextDirection.rtl);
        expect(rtl.px, equals(ltr.px));
        // The physical left pixel is red and the physical right pixel is blue.
        expect(rtl.px[0], red);
        expect(rtl.px[rtl.w - 1], blue);

        final tapped = <(int, int)>[];
        await tester.pumpWidget(
          Directionality(
            textDirection: ui.TextDirection.rtl,
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(160, 80),
                devicePixelRatio: 1,
              ),
              child: Align(
                alignment: AlignmentDirectional.topStart,
                child: PixelView(
                  pixels: pixels,
                  width: w,
                  height: h,
                  onTapPixel: (x, y) => tapped.add((x, y)),
                ),
              ),
            ),
          ),
        );
        await _waitForPicture(tester);
        final rect = tester.getRect(find.byType(PixelView));
        await tester.tapAt(Offset(rect.left + 2, rect.top + 2));
        await tester.tapAt(Offset(rect.right - 2, rect.top + 2));
        expect(tapped.length, 2);
        expect(tapped[0].$1, lessThan(4));
        expect(tapped[1].$1, greaterThan(w - 5));
      },
    );
  });

  group('PixelView inside a coqui_ui Pressable', () {
    double pressedScale(WidgetTester tester) {
      final transform = find.descendant(
        of: find.byType(Pressable),
        matching: find.byType(Transform),
      );
      return tester.widget<Transform>(transform.first).transform.storage[0];
    }

    int dimLayers() {
      var count = 0;
      void visit(Layer? layer) {
        if (layer == null) return;
        if (layer is ColorFilterLayer) count++;
        if (layer is ContainerLayer) {
          var child = layer.firstChild;
          while (child != null) {
            visit(child);
            child = child.nextSibling;
          }
        }
      }

      visit(RendererBinding.instance.renderViews.first.debugLayer);
      return count;
    }

    Widget host(Widget Function(BuildContext) inner) => Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(disableAnimations: false),
        child: Center(
          child: Pressable(
            onPressed: () {},
            builder: (context, _) => inner(context),
          ),
        ),
      ),
    );

    testWidgets('stops the press scale but the target still dims', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          (_) => SizedBox(
            width: 64,
            height: 64,
            child: PixelView(
              pixels: Uint32List(16 * 16),
              width: 16,
              height: 16,
            ),
          ),
        ),
      );
      expect(pressedScale(tester), closeTo(1.0, 1e-6));

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(Pressable)),
      );
      await tester.pump(kPressTimeout);
      await tester.pump(NocheMotion.press);

      expect(pressedScale(tester), closeTo(1.0, 1e-6));
      expect(dimLayers(), 1);

      await gesture.up();
      await tester.pump();
      await tester.pump(NocheMotion.pressBack);
      expect(pressedScale(tester), closeTo(1.0, 1e-6));
      expect(dimLayers(), 0);
    });

    testWidgets('without a PixelView the target scales down', (tester) async {
      await tester.pumpWidget(
        host((_) => const SizedBox(width: 64, height: 64)),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(Pressable)),
      );
      await tester.pump(kPressTimeout);
      await tester.pump(NocheMotion.press);
      expect(pressedScale(tester), lessThan(1.0));
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('leaving the scope detaches, so the press scales again', (
      tester,
    ) async {
      var showPicture = true;
      late StateSetter update;
      await tester.pumpWidget(
        host(
          (_) => StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return SizedBox(
                width: 64,
                height: 64,
                child: showPicture
                    ? PixelView(
                        pixels: Uint32List(16 * 16),
                        width: 16,
                        height: 16,
                      )
                    : null,
              );
            },
          ),
        ),
      );
      update(() => showPicture = false);
      await tester.pump();

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(Pressable)),
      );
      await tester.pump(kPressTimeout);
      await tester.pump(NocheMotion.press);
      expect(pressedScale(tester), lessThan(1.0));
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('attaches once on mount and detaches once on unmount', (
      tester,
    ) async {
      var attached = 0;
      var detached = 0;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: PressScaleLock(
            owner: Object(),
            onAttach: () => attached++,
            onDetach: () => detached++,
            parent: null,
            child: PixelView(pixels: Uint32List(4), width: 2, height: 2),
          ),
        ),
      );
      expect(attached, 1);
      expect(detached, 0);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(attached, 1);
      expect(detached, 1);
    });
  });

  group('PixelView coalesced uploads and buffer reuse', () {
    testWidgets(
      'coalesces ticks under slow decode, reuses RGBA buffer, and disposes old images',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(100, 100);
        addTearDown(tester.view.reset);

        final harness = _SlowDecodeHarness();
        final tick = ChangeNotifier();
        addTearDown(tick.dispose);
        final key = GlobalKey();
        final pixels = _picture(2, 2, (x, y) => red);

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: key,
                child: SizedBox(
                  width: 2,
                  child: PixelView(
                    pixels: pixels,
                    width: 2,
                    height: 2,
                    repaint: tick,
                    debugDecodeImage: harness.decode,
                  ),
                ),
              ),
            ),
          ),
        );

        expect(harness.requests, hasLength(1));
        final req1 = harness.requests[0];
        expect(req1.snapshot, equals(_rgbaBytes(2, 2, red)));

        // Fire 3 ticks while decode #1 is paused in flight.
        pixels.fillRange(0, pixels.length, green);
        tick.notifyListeners();
        pixels.fillRange(0, pixels.length, blue);
        tick.notifyListeners();
        pixels.fillRange(0, pixels.length, yellow);
        tick.notifyListeners();

        // Still only 1 decode in flight, and req1's buffer was not mutated.
        expect(harness.requests, hasLength(1));
        expect(req1.buffer, equals(req1.snapshot));

        // Complete decode #1: red displays and decode #2 starts immediately with
        // the latest (yellow) pixels and the exact same buffer instance.
        final image1 = await harness.complete(tester, req1);
        await tester.pump();

        expect(_ro(tester).image, same(image1));
        expect(image1.debugDisposed, isFalse);
        final cap1 = await _capture(tester, key, 1.0);
        expect(cap1.px.every((c) => c == red), isTrue);

        expect(harness.requests, hasLength(2));
        final req2 = harness.requests[1];
        expect(identical(req1.buffer, req2.buffer), isTrue);
        expect(req2.snapshot, equals(_rgbaBytes(2, 2, yellow)));

        // Complete decode #2: yellow displays and image1 is disposed.
        final image2 = await harness.complete(tester, req2);
        await tester.pump();

        expect(_ro(tester).image, same(image2));
        expect(image1.debugDisposed, isTrue);
        expect(image2.debugDisposed, isFalse);
        final cap2 = await _capture(tester, key, 1.0);
        expect(cap2.px.every((c) => c == yellow), isTrue);
      },
    );

    testWidgets(
      'reallocates buffer and disposes stale in-flight image on size change',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(100, 100);
        addTearDown(tester.view.reset);

        final harness = _SlowDecodeHarness();
        final key = GlobalKey();

        Widget buildView(Uint32List pixels, int w, int h) => Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: w.toDouble(),
                child: PixelView(
                  pixels: pixels,
                  width: w,
                  height: h,
                  debugDecodeImage: harness.decode,
                ),
              ),
            ),
          ),
        );

        await tester.pumpWidget(buildView(_picture(2, 2, (x, y) => red), 2, 2));
        expect(harness.requests, hasLength(1));
        final req1 = harness.requests[0];
        expect(req1.buffer.length, 16);

        // Rebuild with 3x2 while the 2x2 decode is still in flight.
        await tester.pumpWidget(
          buildView(_picture(3, 2, (x, y) => blue), 3, 2),
        );
        expect(harness.requests, hasLength(1));

        // Completing the stale 2x2 decode disposes it without showing it, and
        // immediately kicks off the 3x2 decode with a newly allocated buffer.
        final staleImage = await harness.complete(tester, req1);
        await tester.pump();

        expect(staleImage.debugDisposed, isTrue);
        expect(_ro(tester).image, isNull);
        expect(harness.requests, hasLength(2));
        final req2 = harness.requests[1];
        expect(identical(req1.buffer, req2.buffer), isFalse);
        expect(req2.buffer.length, 24);
        expect(req2.snapshot, equals(_rgbaBytes(3, 2, blue)));

        final freshImage = await harness.complete(tester, req2);
        await tester.pump();

        expect(_ro(tester).image, same(freshImage));
        expect(freshImage.debugDisposed, isFalse);
        final cap = await _capture(tester, key, 1.0);
        expect(cap.w, 3);
        expect(cap.h, 2);
        expect(cap.px.every((c) => c == blue), isTrue);
      },
    );
  });

  group('PixelView image disposal', () {
    testWidgets('unmounting disposes displayed ui.Image', (tester) async {
      final harness = _SlowDecodeHarness();

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: PixelView(
            pixels: _picture(2, 2, (x, y) => red),
            width: 2,
            height: 2,
            debugDecodeImage: harness.decode,
          ),
        ),
      );
      final image = await harness.complete(tester, harness.requests.single);
      await tester.pump();
      expect(image.debugDisposed, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(image.debugDisposed, isTrue);
    });

    testWidgets(
      'in-flight decode completing after unmount is disposed and skips telemetry',
      (tester) async {
        final harness = _SlowDecodeHarness();
        final metrics = <PixelFrameMetrics>[];

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: PixelView(
              pixels: _picture(2, 2, (x, y) => red),
              width: 2,
              height: 2,
              onFrameMetrics: metrics.add,
              debugDecodeImage: harness.decode,
            ),
          ),
        );
        expect(harness.requests, hasLength(1));

        await tester.pumpWidget(const SizedBox.shrink());

        final lateImage = await harness.complete(
          tester,
          harness.requests.single,
        );
        expect(lateImage.debugDisposed, isTrue);
        expect(metrics, isEmpty);
      },
    );

    testWidgets(
      'real ui.decodeImageFromPixels path disposes replaced ui.Image',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(100, 100);
        addTearDown(tester.view.reset);

        final tick = ChangeNotifier();
        addTearDown(tick.dispose);
        final pixels = _picture(2, 2, (x, y) => red);

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: PixelView(
                pixels: pixels,
                width: 2,
                height: 2,
                repaint: tick,
              ),
            ),
          ),
        );
        final first = await _waitForPicture(tester);
        expect(first.debugDisposed, isFalse);

        pixels.fillRange(0, pixels.length, green);
        tick.notifyListeners();
        final second = await _waitForPicture(tester, than: first);
        expect(first.debugDisposed, isTrue);
        expect(second.debugDisposed, isFalse);
      },
    );
  });

  group('PixelView telemetry (PixelFrameMetrics)', () {
    testWidgets(
      'reports tickMs, uploadMs, and droppedFrames across initial, normal, and coalesced burst',
      (tester) async {
        final harness = _SlowDecodeHarness();
        final tick = ChangeNotifier();
        addTearDown(tick.dispose);
        final metrics = <PixelFrameMetrics>[];
        var nowUs = 1000000;

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: PixelView(
              pixels: _picture(2, 2, (x, y) => red),
              width: 2,
              height: 2,
              repaint: tick,
              onFrameMetrics: metrics.add,
              debugDecodeImage: harness.decode,
              debugNowMicros: () => nowUs,
            ),
          ),
        );

        // Initial upload: tickMs == 0.0, droppedFrames == 0.
        nowUs += 2500;
        await harness.complete(tester, harness.requests[0]);
        await tester.pump();
        expect(metrics, [
          const PixelFrameMetrics(tickMs: 0.0, uploadMs: 2.5, droppedFrames: 0),
        ]);

        // Normal single tick: 16.5 ms after initial start, 1.25 ms upload.
        nowUs = 1016500;
        tick.notifyListeners();
        nowUs += 1250;
        await harness.complete(tester, harness.requests[1]);
        await tester.pump();
        expect(
          metrics.last,
          const PixelFrameMetrics(
            tickMs: 16.5,
            uploadMs: 1.25,
            droppedFrames: 0,
          ),
        );

        // Burst: start decode #3 at 1033000, fire 3 extra ticks while in flight.
        nowUs = 1033000;
        tick.notifyListeners();
        tick.notifyListeners();
        tick.notifyListeners();
        tick.notifyListeners();

        // Decode #3 completes 5.0 ms later (at 1038000), immediately triggering
        // coalesced decode #4 with droppedFrames == 2.
        nowUs += 5000;
        await harness.complete(tester, harness.requests[2]);
        await tester.pump();
        expect(
          metrics.last,
          const PixelFrameMetrics(
            tickMs: 16.5,
            uploadMs: 5.0,
            droppedFrames: 0,
          ),
        );

        // Coalesced decode #4 finishes 1.5 ms later.
        nowUs += 1500;
        await harness.complete(tester, harness.requests[3]);
        await tester.pump();
        expect(
          metrics.last,
          const PixelFrameMetrics(tickMs: 5.0, uploadMs: 1.5, droppedFrames: 2),
        );
      },
    );

    testWidgets('onFrameMetrics == null is a strict no-op for clock calls', (
      tester,
    ) async {
      final tick = ChangeNotifier();
      addTearDown(tick.dispose);
      var clockCalls = 0;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: PixelView(
            pixels: _picture(2, 2, (x, y) => red),
            width: 2,
            height: 2,
            repaint: tick,
            debugNowMicros: () {
              clockCalls++;
              return 0;
            },
          ),
        ),
      );
      final first = await _waitForPicture(tester);
      tick.notifyListeners();
      await _waitForPicture(tester, than: first);
      await tester.pumpWidget(const SizedBox.shrink());

      expect(clockCalls, 0);
    });

    test('PixelFrameMetrics value equality, hashCode, and toString', () {
      const a = PixelFrameMetrics(
        tickMs: 16.0,
        uploadMs: 1.5,
        droppedFrames: 2,
      );
      const b = PixelFrameMetrics(
        tickMs: 16.0,
        uploadMs: 1.5,
        droppedFrames: 2,
      );
      const c = PixelFrameMetrics(tickMs: 16.0, uploadMs: 1.5);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
      expect(c.droppedFrames, 0);
      expect(
        a.toString(),
        'PixelFrameMetrics(tickMs: 16.0, uploadMs: 1.5, droppedFrames: 2)',
      );
    });
  });
}

Uint8List _rgbaBytes(int w, int h, int abgr) {
  final px = _picture(w, h, (x, y) => abgr);
  return Uint8List.fromList(px.buffer.asUint8List());
}

class _DecodeRequest {
  _DecodeRequest({
    required this.buffer,
    required this.snapshot,
    required this.width,
    required this.height,
    required this.format,
    required this.callback,
  });

  final Uint8List buffer;
  final Uint8List snapshot;
  final int width;
  final int height;
  final ui.PixelFormat format;
  final ui.ImageDecoderCallback callback;
}

class _SlowDecodeHarness {
  final requests = <_DecodeRequest>[];

  void decode(
    Uint8List pixels,
    int width,
    int height,
    ui.PixelFormat format,
    ui.ImageDecoderCallback callback,
  ) {
    requests.add(
      _DecodeRequest(
        buffer: pixels,
        snapshot: Uint8List.fromList(pixels),
        width: width,
        height: height,
        format: format,
        callback: callback,
      ),
    );
  }

  Future<ui.Image> complete(WidgetTester tester, _DecodeRequest req) async {
    final image = await tester.runAsync(() {
      final c = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        req.snapshot,
        req.width,
        req.height,
        req.format,
        c.complete,
      );
      return c.future;
    });
    req.callback(image!);
    return image;
  }
}
