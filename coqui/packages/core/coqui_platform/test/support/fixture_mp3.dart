import 'dart:typed_data';

/// A few hundred bytes that start with a real MPEG-1 Layer III frame header, then zeros. No decoder
/// runs on the VM; the bytes only need to be bytes.
final Uint8List fixtureMp3 = fixtureBytes(300);

/// [n] bytes: the frame header (as far as it fits), zeros after, and [tag] in the last byte so two
/// variants differ.
Uint8List fixtureBytes(int n, {int tag = 0}) {
  final out = Uint8List(n);
  const head = [0xFF, 0xFB, 0x90, 0x64];
  for (var i = 0; i < head.length && i < n; i++) {
    out[i] = head[i];
  }
  if (n > head.length) out[n - 1] = tag & 0xFF;
  return out;
}
