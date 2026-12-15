import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

enum ListenStatus { stopped, connecting, buffering, playing }

/// Plays a host's live stream a fixed delay behind real time.
///
/// Every listener aims for the same small buffer, [minTarget], so devices stay
/// close to live and to each other. The buffer is checked twice a second: too
/// much and playback speeds up by 3%, too little and it slows down by 3%, and
/// over half a second off it skips ahead in its buffer (or reconnects when far
/// behind). Pitch is preserved while the speed changes. On a shaky network, each dropout
/// raises the target a little, up to [maxTarget]. If the stream drops, it
/// reconnects on its own.
class SyncPlayer extends ChangeNotifier {
  SyncPlayer() {
    _player.stream.error.listen((_) => _reconnectSoon());
    _player.stream.completed.listen((done) {
      if (done) _reconnectSoon();
    });
    _player.stream.buffering.listen((buffering) {
      final skipping = _sinceSkip.elapsed < const Duration(seconds: 2);
      if (buffering &&
          !skipping &&
          status == ListenStatus.playing &&
          _target < maxTarget) {
        _target += const Duration(milliseconds: 250);
      }
    });
  }

  static const minTarget = Duration(milliseconds: 750);
  static const maxTarget = Duration(milliseconds: 2000);
  static const _tolerance = Duration(milliseconds: 150);
  static const _skipAfter = Duration(milliseconds: 500);
  static const _jumpAfter = Duration(seconds: 3);
  static const _startAnyway = Duration(seconds: 6);

  final _player = Player(
    configuration: const PlayerConfiguration(
      title: 'Audio Share',
      bufferSize: 4 * 1024 * 1024,
    ),
  );

  ListenStatus status = ListenStatus.stopped;

  /// How far behind the host playback is, once playing.
  Duration delay = Duration.zero;

  double get volume => _player.state.volume;

  String? _url;
  Duration _target = minTarget;
  Timer? _timer;
  Timer? _retry;
  final _waiting = Stopwatch();
  final _sinceSkip = Stopwatch();

  /// Starts listening to [address], such as `192.168.1.20:8000`.
  Future<void> play(String address) async {
    _url = streamUrl(address);
    _target = minTarget;
    await _open();
  }

  Future<void> stop() async {
    _url = null;
    _timer?.cancel();
    _retry?.cancel();
    await _player.stop();
    _set(ListenStatus.stopped);
  }

  Future<void> setVolume(double volume) async {
    await _player.setVolume(volume);
    notifyListeners();
  }

  /// Turns what a listener types into the Opus stream URL:
  ///
  /// * `192.168.1.20` or `192.168.1.20:8000` → a host on the same network
  ///   (plain HTTP, port 8000 by default).
  /// * `live.example.com` → a relay (HTTPS); `relay.example.com:8080` → a
  ///   relay without a proxy (plain HTTP).
  /// * A full `http://` or `https://` URL is used as given.
  static String streamUrl(String address) {
    final text = address.trim();
    final hasScheme = text.contains('://');
    var uri = Uri.parse(hasScheme ? text : 'http://$text');
    if (!hasScheme) {
      final local =
          uri.hasPort ||
          uri.host == 'localhost' ||
          InternetAddressPattern.isIp(uri.host) ||
          !uri.host.contains('.');
      uri = local
          ? uri.replace(port: uri.hasPort ? uri.port : 8000)
          : uri.replace(scheme: 'https');
    }
    var path = uri.path.replaceAll(RegExp(r'/+$'), '');
    if (!RegExp(r'/live(\.\w+)?$').hasMatch(path)) path = '$path/live';
    return uri.replace(path: path).toString();
  }

  Future<void> _open() async {
    final url = _url;
    if (url == null) return;
    _timer?.cancel();
    _retry?.cancel();
    _set(ListenStatus.connecting);
    await _player.setRate(1);
    // Open paused, then start once the buffer reaches the target.
    await _player.open(Media(url), play: false);
    _waiting
      ..reset()
      ..start();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
  }

  void _tick() {
    final state = _player.state;
    final ahead = state.buffer - state.position;
    if (status != ListenStatus.playing) {
      if (ahead > Duration.zero) _set(ListenStatus.buffering);
      if (ahead >= _target || _waiting.elapsed > _startAnyway) {
        _player.play();
        _set(ListenStatus.playing);
      }
      return;
    }
    if (ahead > _target + _jumpAfter) return _reconnectSoon(now: true);
    if (ahead > _target + _skipAfter) {
      // Skip ahead within what's already buffered.
      _sinceSkip
        ..reset()
        ..start();
      _player.seek(state.buffer - _target);
      return;
    }
    final rate = switch (ahead - _target) {
      final d when d > _tolerance => 1.03,
      final d when d < -_tolerance => 0.97,
      final d when d.abs() < const Duration(milliseconds: 50) => 1.0,
      _ => state.rate, // inside the band: keep correcting until centred
    };
    if (rate != state.rate) _player.setRate(rate);
    delay = ahead;
    notifyListeners();
  }

  void _reconnectSoon({bool now = false}) {
    if (_url == null || (_retry?.isActive ?? false)) return;
    _timer?.cancel();
    _set(ListenStatus.connecting);
    _retry = Timer(now ? Duration.zero : const Duration(seconds: 2), _open);
  }

  void _set(ListenStatus s) {
    if (status == s) return;
    status = s;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _retry?.cancel();
    _player.dispose();
    super.dispose();
  }
}

/// Recognises IPv4 and IPv6 literals without needing dart:io (web).
abstract final class InternetAddressPattern {
  static final _ipv4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');
  static bool isIp(String host) => _ipv4.hasMatch(host) || host.contains(':');
}
