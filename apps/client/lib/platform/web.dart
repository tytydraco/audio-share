import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../sync_player.dart';

/// Plays one live stream with a plain `<audio>` element, which browsers keep
/// playing with the screen off (a `<video>` element would be paused).
class Engine {
  static void init() {}

  /// Opus where the browser plays it, as it's smaller and better; MP3
  /// otherwise, such as on older Safari.
  static final prefersMp3 = web.HTMLAudioElement()
      .canPlayType('audio/ogg; codecs=opus')
      .isEmpty;

  Engine({
    required void Function() onFailed,
    required void Function() onStall,
  }) {
    // Speed changes resample instead of time-stretching, which made music
    // choppy; a brief, slight pitch shift is far less noticeable.
    _audio
      ..preservesPitch = false
      ..preload = 'none'
      ..onerror = ((web.Event _) => onFailed()).toJS
      ..onended = ((web.Event _) => onFailed()).toJS
      ..onwaiting = ((web.Event _) => onStall()).toJS;
  }

  final _audio = web.HTMLAudioElement();

  Duration get ahead {
    final buffered = _audio.buffered;
    if (buffered.length == 0) return Duration.zero;
    final seconds = buffered.end(buffered.length - 1) - _audio.currentTime;
    return Duration(microseconds: (seconds * 1e6).round());
  }

  double get rate => _audio.playbackRate;
  double get volume => _audio.volume;

  /// Loads [url] and starts at once: browsers only allow starting playback
  /// right after a tap, and they don't fetch a stream until it plays.
  Future<void> open(String url) async {
    _audio
      ..playbackRate = 1
      ..src = '$url?t=${DateTime.now().millisecondsSinceEpoch}';
    play();
  }

  void play() {
    if (_audio.paused) _audio.play().toDart.ignore();
  }

  Future<void> stop() async {
    _audio
      ..pause()
      ..removeAttribute('src')
      ..load();
  }

  void skip(Duration by) => _audio.currentTime += by.inMicroseconds / 1e6;
  void setRate(double rate) => _audio.playbackRate = rate;
  Future<void> setVolume(double volume) async => _audio.volume = volume;
  void dispose() => stop();
}

/// Lock-screen controls and the song. Playback itself already continues in the
/// background.
Future<void> enableBackground(SyncPlayer player) async {
  final session = web.window.navigator.mediaSession;
  Object? shown = 0; // never a song, so the first call always describes
  void describe() {
    if (player.song == shown) return;
    shown = player.song;
    session.metadata = web.MediaMetadata(
      web.MediaMetadataInit(
        title: player.song?.title ?? 'Radio Client',
        artist: player.song?.artist ?? 'Live',
      ),
    );
  }

  describe();
  player.addListener(describe);
  session
    ..setActionHandler('play', (() => player.resume()).toJS)
    ..setActionHandler('pause', (() => player.stop()).toJS)
    ..setActionHandler('stop', (() => player.stop()).toJS);
}
