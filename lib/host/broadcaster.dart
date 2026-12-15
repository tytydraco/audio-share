import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_stream/audio_stream.dart';
import 'package:flutter/foundation.dart';
import 'package:system_audio_capture/system_audio_capture.dart';

import 'encoder.dart';
import 'ffmpeg_kit_runner.dart';
import 'stream_server.dart';

enum BroadcastStatus { idle, starting, live }

/// Where a broadcast goes.
sealed class BroadcastTarget {}

/// Serve listeners from this computer on [port] (same network, or a
/// forwarded port).
class DirectTarget extends BroadcastTarget {
  DirectTarget(this.port);
  final int port;
}

/// Push to a relay server; nobody needs an open port.
class RelayTarget extends BroadcastTarget {
  RelayTarget(this.server, this.room);

  /// Such as `live.tytydraco.xyz` or `http://192.168.1.5:8080`.
  final String server;
  final String room;

  /// The room's base URL. HTTPS unless the server names a scheme.
  Uri get url {
    final base = server.trim().contains('://')
        ? server.trim()
        : 'https://${server.trim()}';
    return Uri.parse(base).replace(path: '/${room.trim().toLowerCase()}/');
  }

  /// What listeners type in, such as `live.tytydraco.xyz/myroom`.
  String get address {
    final u = url;
    final host = u.hasPort && u.port != (u.scheme == 'https' ? 443 : 80)
        ? '${u.host}:${u.port}'
        : u.host;
    return u.scheme == 'https'
        ? '$host/${room.trim().toLowerCase()}'
        : '${u.scheme}://$host/${room.trim().toLowerCase()}';
  }
}

/// Wires capture, encoder and server (or relay) together for the Host screen.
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
  Future<void> Function()? _stopOutput;
  final _subscriptions = <StreamSubscription<Object?>>[];

  Future<void> start(BroadcastTarget target) async {
    if (status != BroadcastStatus.idle) return;
    _set(BroadcastStatus.starting, error: null);
    try {
      final capture = _capture = SystemAudioCapture.start();
      final encoder = _encoder = await Encoder.start(
        sampleRate: capture.sampleRate,
        channels: capture.channels,
        run: run,
      );
      final Stream<int> counts;
      switch (target) {
        case DirectTarget(:final port):
          final server = await StreamServer.start(
            port: port,
            opus: encoder.opus,
            mp3: encoder.mp3,
          );
          _stopOutput = server.stop;
          counts = server.listenerCounts;
          addresses = await _localAddresses(port);
        case RelayTarget():
          final relay = RelayPublisher(
            room: target.url,
            opus: encoder.opus,
            mp3: encoder.mp3,
          );
          _stopOutput = relay.stop;
          counts = relay.listenerCounts;
          addresses = [target.address];
          _subscriptions.add(
            relay.errors.listen((e) {
              error = e;
              notifyListeners();
            }),
          );
      }
      _subscriptions
        ..add(
          capture.pcm.listen((pcm) {
            encoder.add(pcm);
            level.value = max(_peak(pcm), level.value * 0.8);
          }),
        )
        ..add(
          counts.listen((n) {
            listeners = n;
            if (n > 0) error = null; // the relay is clearly reachable
            notifyListeners();
          }),
        );
      encoder.done.then((failure) {
        if (_encoder == encoder) stop(error: failure ?? 'Encoder stopped');
      });
      _set(BroadcastStatus.live);
    } catch (e) {
      await stop(
        error: e is SocketException && target is DirectTarget
            ? 'Port ${target.port} is in use'
            : '$e',
      );
    }
  }

  Future<void> stop({String? error}) async {
    final capture = _capture, encoder = _encoder, stopOutput = _stopOutput;
    _capture = null;
    _encoder = null;
    _stopOutput = null;
    for (final s in _subscriptions) {
      await s.cancel();
    }
    _subscriptions.clear();
    await capture?.stop();
    await stopOutput?.call();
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
