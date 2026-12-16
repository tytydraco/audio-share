import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:audio_stream/song.dart';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import '../sync_player.dart';

/// Plays one live stream with media_kit (libmpv).
class Engine {
  static void init() => MediaKit.ensureInitialized();

  /// Ogg Opus: smaller and better than MP3 at the same quality.
  static const prefersMp3 = false;

  Engine({
    required void Function() onFailed,
    required void Function() onStall,
  }) {
    _player.stream.error.listen((_) => onFailed());
    _player.stream.completed.listen((done) {
      if (done) onFailed();
    });
    _player.stream.buffering.listen((buffering) {
      if (buffering) onStall();
    });
  }

  final _player = Player(
    configuration: const PlayerConfiguration(
      title: 'Radio Client',
      bufferSize: 4 * 1024 * 1024,
    ),
  );

  /// How much audio is buffered past the playback position.
  Duration get ahead => _player.state.buffer - _player.state.position;
  double get rate => _player.state.rate;
  double get volume => _player.state.volume / 100;

  /// Loads [url] paused.
  Future<void> open(String url) async {
    await _player.setRate(1);
    await _player.open(
      Media(url, httpHeaders: {'User-Agent': _userAgent}),
      play: false,
    );
  }

  void play() => _player.play();
  Future<void> stop() => _player.stop();
  void skip(Duration by) => _player.seek(_player.state.position + by);
  void setRate(double rate) => _player.setRate(rate);
  Future<void> setVolume(double volume) => _player.setVolume(volume * 100);
  void dispose() => _player.dispose();

  /// Tells the host which kind of device is listening.
  static final _userAgent =
      'RadioClient (${switch (defaultTargetPlatform) {
        TargetPlatform.android => 'Android',
        TargetPlatform.iOS => 'iOS',
        TargetPlatform.macOS => 'macOS',
        TargetPlatform.windows => 'Windows',
        TargetPlatform.linux => 'Linux',
        _ => 'Other',
      }})';
}

/// Keeps playing with the screen off on phones, with lock-screen and
/// notification controls. Desktops need nothing.
Future<void> enableBackground(SyncPlayer player) async {
  if (defaultTargetPlatform != TargetPlatform.android &&
      defaultTargetPlatform != TargetPlatform.iOS) {
    return;
  }
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.music());
  await AudioService.init(
    builder: () => _Controls(player),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.audioshare.radio_client.playback',
      androidNotificationChannelName: 'Playback',
      androidNotificationOngoing: true,
    ),
  );
}

class _Controls extends BaseAudioHandler {
  _Controls(this._player) {
    mediaItem.add(const MediaItem(id: 'live', title: 'Radio Client'));
    _player.addListener(_update);
  }

  final SyncPlayer _player;

  @override
  Future<void> play() => _player.resume();

  @override
  Future<void> pause() => _player.stop();

  @override
  Future<void> stop() => _player.stop();

  Song? _song;

  void _update() {
    if (_player.song != _song) {
      _song = _player.song;
      mediaItem.add(
        MediaItem(
          id: 'live',
          title: _song?.title ?? 'Radio Client',
          artist: _song?.artist,
        ),
      );
    }
    final status = _player.status;
    final on = status != ListenStatus.stopped;
    if (on == playbackState.value.playing &&
        (status == ListenStatus.playing) ==
            (playbackState.value.processingState ==
                AudioProcessingState.ready)) {
      return;
    }
    playbackState.add(
      PlaybackState(
        controls: [on ? MediaControl.stop : MediaControl.play],
        playing: on,
        processingState: switch (status) {
          ListenStatus.stopped => AudioProcessingState.idle,
          ListenStatus.playing => AudioProcessingState.ready,
          _ => AudioProcessingState.buffering,
        },
      ),
    );
  }
}
