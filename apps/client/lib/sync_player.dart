import 'dart:async';
import 'dart:collection';

import 'dart:convert';

import 'package:audio_stream/address.dart';
import 'package:audio_stream/song.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'platform.dart';

enum ListenStatus { stopped, connecting, buffering, playing }

/// Plays a host's live stream a fixed delay behind real time.
///
/// Every listener aims for the same small buffer, [minTarget], so devices stay
/// close to live and to each other. The buffer is checked twice a second: too
/// much and playback speeds up by 3%, too little and it slows down by 3%, and
/// over a second off it skips ahead in its buffer (or reconnects when far
/// behind). Pitch is preserved while the speed changes. On a shaky network,
/// each dropout raises the target a little, up to [maxTarget]. If the stream
/// drops, it reconnects on its own.
class SyncPlayer extends ChangeNotifier {
  SyncPlayer() {
    _engine = Engine(onFailed: _reconnectSoon, onStall: _stalled);
  }

  static const minTarget = Duration(milliseconds: 750);
  static const maxTarget = Duration(milliseconds: 2000);
  static const _tolerance = Duration(milliseconds: 150);
  static const _skipAfter = Duration(seconds: 1);
  static const _window = 8; // ticks: 4 seconds
  static const _jumpAfter = Duration(seconds: 3);
  static const _startAnyway = Duration(seconds: 6);

  late final Engine _engine;

  ListenStatus status = ListenStatus.stopped;

  /// How far behind the host playback is, once playing.
  Duration delay = Duration.zero;

  /// From 0 to 1.
  double get volume => _engine.volume;

  /// What the host is playing, if it says; changes when listeners hear it.
  Song? song;

  /// The last address played, which [resume] plays again.
  String? address;

  String? _url;
  Duration _target = minTarget;
  Timer? _timer;
  Timer? _retry;
  final _waiting = Stopwatch();
  final _sinceSkip = Stopwatch();
  final _recent = Queue<Duration>();
  Timer? _songPoll;
  Timer? _songDelay;
  Song? _nextSong;

  /// Starts listening to [address], such as `192.168.1.20:8000`.
  Future<void> play(String address) async {
    this.address = address;
    _url = streamUrl(address, mp3: Engine.prefersMp3);
    _target = minTarget;
    _songPoll?.cancel();
    _songPoll = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _checkSong(statusUrl(address)),
    );
    _checkSong(statusUrl(address));
    await _open();
  }

  /// Plays the last address again, as from a lock-screen play button.
  Future<void> resume() async {
    if (address case final a? when status == ListenStatus.stopped) {
      await play(a);
    }
  }

  Future<void> stop() async {
    _url = null;
    _songPoll?.cancel();
    _songDelay?.cancel();
    _nextSong = song = null;
    _timer?.cancel();
    _retry?.cancel();
    await _engine.stop();
    _set(ListenStatus.stopped);
  }

  Future<void> setVolume(double volume) async {
    await _engine.setVolume(volume);
    notifyListeners();
  }

  Future<void> _open() async {
    final url = _url;
    if (url == null) return;
    _timer?.cancel();
    _retry?.cancel();
    _set(ListenStatus.connecting);
    _recent.clear();
    // Open, then start once the buffer reaches the target.
    await _engine.open(url);
    _waiting
      ..reset()
      ..start();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
  }

  void _tick() {
    final ahead = _engine.ahead;
    if (status != ListenStatus.playing) {
      if (ahead > Duration.zero) _set(ListenStatus.buffering);
      if (ahead >= _target || _waiting.elapsed > _startAnyway) {
        _engine.play();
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
      _engine.skip(lag - _target);
      return;
    }
    final rate = switch (lag - _target) {
      final d when d > _tolerance => 1.03,
      final d when d < -_tolerance => 0.97,
      final d when d.abs() < const Duration(milliseconds: 50) => 1.0,
      _ => _engine.rate, // inside the band: keep correcting until centred
    };
    if (rate != _engine.rate) _engine.setRate(rate);
  }

  /// Each dropout while playing adds a little margin, except right after a
  /// skip, which briefly empties the buffer on purpose.
  void _stalled() {
    final skipping = _sinceSkip.elapsed < const Duration(seconds: 2);
    if (!skipping && status == ListenStatus.playing && _target < maxTarget) {
      _target += const Duration(milliseconds: 250);
    }
  }

  /// Fetches the song from the host's status, and shows a change once
  /// playback reaches it, about one buffer later.
  Future<void> _checkSong(String url) async {
    Song? next;
    try {
      final response = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 3));
      final status = jsonDecode(response.body) as Map;
      next = status['live'] == true ? Song.fromJson(status['song']) : null;
    } on Object {
      return; // keep showing what we had
    }
    if (_url == null || next == _nextSong) return;
    _nextSong = next;
    _songDelay?.cancel();
    _songDelay = Timer(
      status == ListenStatus.playing ? delay : Duration.zero,
      () {
        song = next;
        notifyListeners();
      },
    );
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
    _songPoll?.cancel();
    _songDelay?.cancel();
    _engine.dispose();
    super.dispose();
  }
}
