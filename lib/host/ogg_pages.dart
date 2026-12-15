import 'dart:typed_data';

/// Splits an Ogg byte stream into whole pages.
///
/// Feed it bytes in any chunk sizes; it returns each complete page once all of
/// its bytes have arrived.
class OggPageSplitter {
  final _buffer = BytesBuilder(copy: false);
  Uint8List _pending = Uint8List(0);

  List<OggPage> add(Uint8List bytes) {
    _buffer
      ..add(_pending)
      ..add(bytes);
    final data = _buffer.takeBytes();
    final pages = <OggPage>[];
    var offset = 0;
    while (data.length - offset >= 27) {
      if (!_isCapture(data, offset)) {
        offset++; // resync on corrupt input
        continue;
      }
      final segments = data[offset + 26];
      final headerLength = 27 + segments;
      if (data.length - offset < headerLength) break;
      var bodyLength = 0;
      for (var i = 0; i < segments; i++) {
        bodyLength += data[offset + 27 + i];
      }
      final end = offset + headerLength + bodyLength;
      if (end > data.length) break;
      pages.add(OggPage(Uint8List.sublistView(data, offset, end)));
      offset = end;
    }
    _pending = Uint8List.sublistView(data, offset);
    return pages;
  }

  static bool _isCapture(Uint8List d, int i) =>
      d[i] == 0x4f && d[i + 1] == 0x67 && d[i + 2] == 0x67 && d[i + 3] == 0x53;
}

class OggPage {
  OggPage(this.bytes);
  final Uint8List bytes;

  /// Granule position; 0 on the Opus header pages, which carry no audio.
  int get granule =>
      ByteData.sublistView(bytes, 6, 14).getInt64(0, Endian.little);
}
