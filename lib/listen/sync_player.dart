import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

enum ListenStatus { stopped, connecting, buffering, playing }

/// Plays a host's live stream a fixed delay behind real time.
///
/// Every listener aims for the same small buffer, [minTarget], so devices stay
/// close to live and to each other. The buffer is checked twice a second: too
/// much and playback speeds up by 3%, too little and it slows down by 3%, and
/// over a second off it skips ahead in its buffer (or reconnects when far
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
  static const _skipAfter = Duration(seconds: 1);
  static const _window = 8; // ticks: 4 seconds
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
  final _recent = Queue<Duration>();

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

  /// Turns what a listener types, such as `192.168.1.20` or
  /// `ssh.tytydraco.xyz:8080`, into the Opus stream URL. Plain HTTP and port
  /// 8000 unless the address says otherwise.
  static String streamUrl(String address) {
    final text = address.trim();
    var uri = Uri.parse(text.contains('://') ? text : 'http://$text');
    if (!uri.hasPort && uri.scheme == 'http') uri = uri.replace(port: 8000);
    var path = uri.path.replaceAll(RegExp(r'/+$'), '');
    if (!RegExp(r'/live(\.\w+)?$').hasMatch(path)) path = '$path/live';
    return uri.replace(path: path).toString();
  }

  /// Tells the host which kind of device is listening.
  static final _userAgent =
      'AudioShare (${switch (defaultTargetPlatform) {
        TargetPlatform.android => 'Android',
        TargetPlatform.iOS => 'iOS',
        TargetPlatform.macOS => 'macOS',
        TargetPlatform.windows => 'Windows',
        TargetPlatform.linux => 'Linux',
        _ => 'Other',
      }})';

  Future<void> _open() async {
    final url = _url;
    if (url == null) return;
    _timer?.cancel();
    _retry?.cancel();
    _set(ListenStatus.connecting);
    _recent.clear();
    await _player.setRate(1);
    // Open paused, then start once the buffer reaches the target.
    await _player.open(
      Media(url, httpHeaders: {'User-Agent': _userAgent}),
      play: false,
    );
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
    // Data arrives in bursts, so judge by the smallest buffer seen over the
    // last few seconds; reacting to every burst made playback stutter.
    _recent.add(ahead);
    if (_recent.length > _window) _recent.removeFirst();
    if (_recent.length < _window) return;
    final lag = _recent.reduce((a, b) => a < b ? a : b);
    delay = lag;
    notifyListeners();
    if (lag > _target + _jumpAfter) return _reconnectSoon(now: true);
    if (lag > _target + _skipAfter) {
      // Skip ahead within what's already buffered; then measure afresh.
      _sinceSkip
        ..reset()
        ..start();
      _recent.clear();
      _player.seek(state.position + lag - _target);
      return;
    }
    final rate = switch (lag - _target) {
      final d when d > _tolerance => 1.03,
      final d when d < -_tolerance => 0.97,
      final d when d.abs() < const Duration(milliseconds: 50) => 1.0,
      _ => state.rate, // inside the band: keep correcting until centred
    };
    if (rate != state.rate) _player.setRate(rate);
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
