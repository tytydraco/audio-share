/// What the computer is playing, read from the system's media controls: MPRIS
/// on Linux, Global System Media Transport Controls on Windows, and the
/// Now Playing service on macOS through mediaremote-adapter.
library;

import 'dart:async';
import 'dart:io';

import 'package:audio_stream/audio_stream.dart';

import 'src/linux.dart';
import 'src/macos.dart';
import 'src/windows.dart';

/// Emits the song playing now whenever it changes, and null when nothing is
/// playing or the system can't tell. Errors are swallowed: missing song
/// info never matters enough to interrupt anything.
Stream<Song?> watchNowPlaying() {
  final Stream<Song?> source;
  if (Platform.isLinux) {
    source = poll(mprisSong);
  } else if (Platform.isWindows) {
    try {
      final native = WindowsNowPlaying();
      source = poll(native.read, onStop: native.stop);
    } on Object {
      return const Stream.empty();
    }
  } else if (Platform.isMacOS) {
    source = macosSongs();
  } else {
    source = const Stream.empty();
  }
  return source.distinct();
}

/// Calls [read] every 2 seconds while listened to.
Stream<Song?> poll(Future<Song?> Function() read, {void Function()? onStop}) {
  Timer? timer;
  late final StreamController<Song?> controller;
  Future<void> tick() async {
    Song? song;
    try {
      song = await read();
    } on Object {
      song = null;
    }
    if (!controller.isClosed) controller.add(song);
  }

  controller = StreamController<Song?>(
    onListen: () {
      tick();
      timer = Timer.periodic(const Duration(seconds: 2), (_) => tick());
    },
    onCancel: () {
      timer?.cancel();
      onStop?.call();
      return controller.close();
    },
  );
  return controller.stream;
}
