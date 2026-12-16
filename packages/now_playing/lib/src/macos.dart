import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_stream/audio_stream.dart';

/// Streams what's playing from mediaremote-adapter.
///
/// macOS only lets Apple-signed programs read Now Playing, so the adapter
/// (built into now_playing.framework from macos/mediaremote-adapter) is
/// loaded by the system's own /usr/bin/perl, which prints a JSON line on
/// every change. If that stops working on some macOS release, this simply
/// emits nothing.
Stream<Song?> macosSongs() {
  Process? process;
  late final StreamController<Song?> controller;
  controller = StreamController<Song?>(
    onListen: () async {
      // Radio Host.app/Contents/MacOS/Radio Host → Contents/Frameworks.
      final contents = File(Platform.resolvedExecutable).parent.parent.path;
      final framework = '$contents/Frameworks/now_playing.framework';
      try {
        final p = process = await Process.start('/usr/bin/perl', [
          '$framework/Resources/mediaremote-adapter.pl',
          framework,
          'stream',
          '--no-diff',
          '--no-artwork',
          '--debounce=300',
        ]);
        p.stderr.drain<void>();
        p.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .map(_parse)
            .listen(controller.add, onDone: controller.close);
      } on Object {
        await controller.close();
      }
    },
    onCancel: () {
      process?.kill();
      return controller.close();
    },
  );
  return controller.stream;
}

Song? _parse(String line) {
  try {
    final payload = (jsonDecode(line) as Map)['payload'];
    if (payload is! Map || payload['playing'] != true) return null;
    return Song.fromJson(payload);
  } on FormatException {
    return null;
  }
}
