import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:system_audio_capture/system_audio_capture.dart';

import 'encoder.dart';
import 'ffmpeg_kit_runner.dart';
import 'stream_server.dart';

enum BroadcastStatus { idle, starting, live }

/// Wires capture, encoder and server together for the Host screen.
class Broadcaster extends ChangeNotifier {
  Broadcaster({this.run = ffmpegKitRunner});

  final FfmpegRunner run;

  BroadcastStatus status = BroadcastStatus.idle;
  String? error;
  int listeners = 0;

  /// Addresses listeners can use, such as `192.168.1.20:8000`.
  List<String> addresses = const [];

  /// Peak level of the captured audio, 0 to 1, with a short decay.
  final level = ValueNotifier<double>(0);

  SystemAudioCapture? _capture;
  Encoder? _encoder;
  StreamServer? _server;

  Future<void> start(int port) async {
    if (status != BroadcastStatus.idle) return;
    _set(BroadcastStatus.starting, error: null);
    try {
      final capture = _capture = SystemAudioCapture.start();
      final encoder = _encoder = await Encoder.start(
        sampleRate: capture.sampleRate,
        channels: capture.channels,
        run: run,
      );
      final server = _server = await StreamServer.start(
        port: port,
        opus: encoder.opus,
        mp3: encoder.mp3,
      );
      capture.pcm.listen((pcm) {
        encoder.add(pcm);
        level.value = max(_peak(pcm), level.value * 0.8);
      });
      server.listenerCounts.listen((n) {
        listeners = n;
        notifyListeners();
      });
      encoder.done.then((failure) {
        if (_encoder == encoder) stop(error: failure ?? 'Encoder stopped');
      });
      addresses = await _localAddresses(port);
      _set(BroadcastStatus.live);
    } catch (e) {
      await stop(error: e is SocketException ? 'Port $port is in use' : '$e');
    }
  }

  Future<void> stop({String? error}) async {
    final capture = _capture, encoder = _encoder, server = _server;
    _capture = null;
    _encoder = null;
    _server = null;
    await capture?.stop();
    await server?.stop();
    await encoder?.stop();
    listeners = 0;
    level.value = 0;
    _set(BroadcastStatus.idle, error: error);
  }

  void _set(BroadcastStatus s, {String? error}) {
    status = s;
    this.error = error;
    notifyListeners();
  }

  static double _peak(Float32List pcm) {
    var peak = 0.0;
    for (final s in pcm) {
      final a = s.abs();
      if (a > peak) peak = a;
    }
    return min(peak, 1);
  }

  static Future<List<String>> _localAddresses(int port) async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    return [
      for (final i in interfaces)
        for (final a in i.addresses)
          if (!a.isLoopback && !a.isLinkLocal) '${a.address}:$port',
    ];
  }

  @override
  void dispose() {
    stop();
    level.dispose();
    super.dispose();
  }
}
