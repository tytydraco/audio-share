import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_stream/audio_stream.dart';
import 'package:flutter/foundation.dart';
import 'package:now_playing/now_playing.dart';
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

/// Push to a relay server; nobody needs an open port. A relay carries one
/// broadcast at a time.
class RelayTarget extends BroadcastTarget {
  RelayTarget(this.host, this.port);

  /// Such as `ssh.tytydraco.xyz`.
  final String host;
  final int port;

  Uri get url => Uri(scheme: 'http', host: host.trim(), port: port, path: '/');

  /// What listeners type in, such as `ssh.tytydraco.xyz:8080`.
  String get address => '${host.trim()}:$port';
}

/// Wires capture, encoder and server (or relay) together for the Host screen.
class Broadcaster extends ChangeNotifier {
  Broadcaster({this.run = ffmpegKitRunner}) {
    _nowPlaying = watchNowPlaying().listen((song) {
      detectedSong = song;
      _songChanged();
    });
  }

  final FfmpegRunner run;

  BroadcastStatus status = BroadcastStatus.idle;
  String? error;

  /// Who is listening, earliest first.
  List<ListenerInfo> listeners = const [];

  /// Addresses listeners can use, such as `192.168.1.20:8000`.
  List<String> addresses = const [];

  /// Peak level of the audio being sent, 0 to 1, with a short decay.
  final level = ValueNotifier<double>(0);

  /// Output volume, 0 to 1; changes apply live.
  double get volume => _volume;
  set volume(double value) {
    _volume = value;
    notifyListeners();
  }

  double _volume = 1;

  /// Sends silence while true, without stopping the broadcast.
  bool get muted => _muted;
  set muted(bool value) {
    _muted = value;
    notifyListeners();
  }

  bool _muted = false;

  /// What the computer's media controls say is playing.
  Song? detectedSong;

  /// A title the host typed in, shown instead of [detectedSong].
  String get typedSong => _typedSong;
  set typedSong(String value) {
    _typedSong = value.trim();
    _songChanged();
  }

  String _typedSong = '';

  /// What listeners see.
  Song? get song => _typedSong.isEmpty ? detectedSong : Song(title: _typedSong);

  void Function(Song?)? _sendSong;
  late final StreamSubscription<Song?> _nowPlaying;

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
      final Stream<List<ListenerInfo>> changes;
      switch (target) {
        case DirectTarget(:final port):
          final server = await StreamServer.start(
            port: port,
            opus: encoder.opus,
            mp3: encoder.mp3,
          );
          _stopOutput = server.stop;
          _sendSong = (song) => server.song = song;
          changes = server.listenerChanges;
          addresses = await _localAddresses(port);
        case RelayTarget():
          final relay = RelayPublisher(
            relay: target.url,
            opus: encoder.opus,
            mp3: encoder.mp3,
          );
          _stopOutput = relay.stop;
          _sendSong = (song) => relay.song = song;
          changes = relay.listenerChanges;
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
            _applyGain(pcm);
            encoder.add(pcm);
            level.value = max(_peak(pcm), level.value * 0.8);
          }),
        )
        ..add(
          changes.listen((list) {
            listeners = list;
            error = null; // the host or relay is clearly reachable
            notifyListeners();
          }),
        );
      encoder.done.then((failure) {
        if (_encoder == encoder) stop(error: failure ?? 'Encoder stopped');
      });
      _sendSong?.call(song);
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
    _sendSong = null;
    for (final s in _subscriptions) {
      await s.cancel();
    }
    _subscriptions.clear();
    await capture?.stop();
    await stopOutput?.call();
    await encoder?.stop();
    listeners = const [];
    level.value = 0;
    _set(BroadcastStatus.idle, error: error);
  }

  void _songChanged() {
    _sendSong?.call(song);
    notifyListeners();
  }

  void _set(BroadcastStatus s, {String? error}) {
    status = s;
    this.error = error;
    notifyListeners();
  }

  void _applyGain(Float32List pcm) {
    // Squared, so the slider feels even to the ear.
    final gain = _muted ? 0.0 : _volume * _volume;
    if (gain == 1) return;
    for (var i = 0; i < pcm.length; i++) {
      pcm[i] *= gain;
    }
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
    _nowPlaying.cancel();
    stop();
    level.dispose();
    super.dispose();
  }
}
