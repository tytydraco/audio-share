import 'dart:ffi';

import 'package:audio_stream/audio_stream.dart';
import 'package:ffi/ffi.dart';

/// The native watcher in windows/now_playing.cpp, which polls on its own
/// thread while running.
class WindowsNowPlaying {
  WindowsNowPlaying() {
    _lib.lookupFunction<Void Function(), void Function()>('np_start')();
  }

  final _lib = DynamicLibrary.open('now_playing.dll');
  late final _get = _lib
      .lookupFunction<
        Int32 Function(Pointer<Uint8>, Int32),
        int Function(Pointer<Uint8>, int)
      >('np_get');

  Future<Song?> read() async {
    const size = 4096;
    final buffer = malloc<Uint8>(size);
    try {
      final length = _get(buffer, size);
      if (length <= 0 || length >= size) return null;
      final text = buffer.cast<Utf8>().toDartString(length: length);
      final parts = text.split('\x1f');
      return Song.fromJson({'title': parts.first, 'artist': parts.last});
    } finally {
      malloc.free(buffer);
    }
  }

  void stop() =>
      _lib.lookupFunction<Void Function(), void Function()>('np_stop')();
}
