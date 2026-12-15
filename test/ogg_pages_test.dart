import 'dart:typed_data';

import 'package:audio_share/host/ogg_pages.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List page(int granule, List<int> body) {
  final header = ByteData(28)
    ..setUint32(0, 0x4f676753) // "OggS"
    ..setInt64(6, granule, Endian.little)
    ..setUint8(26, 1) // one segment
    ..setUint8(27, body.length);
  return Uint8List.fromList([...header.buffer.asUint8List(), ...body]);
}

void main() {
  test('reassembles pages split across chunks', () {
    final stream = Uint8List.fromList([
      ...page(0, [1, 2, 3]),
      ...page(960, [4, 5]),
    ]);
    final splitter = OggPageSplitter();
    final pages = <OggPage>[];
    for (var i = 0; i < stream.length; i += 7) {
      final end = i + 7 < stream.length ? i + 7 : stream.length;
      pages.addAll(splitter.add(Uint8List.sublistView(stream, i, end)));
    }
    expect(pages.map((p) => p.granule), [0, 960]);
    expect(pages.last.bytes.sublist(28), [4, 5]);
  });

  test('skips garbage before a page', () {
    final pages = OggPageSplitter().add(
      Uint8List.fromList([
        9,
        9,
        9,
        ...page(42, [7]),
      ]),
    );
    expect(pages.single.granule, 42);
  });
}
