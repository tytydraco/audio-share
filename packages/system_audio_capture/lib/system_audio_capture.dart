/// Captures everything the computer is playing (Linux, Windows, macOS).
library;

import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// A running capture of the system's audio output.
///
/// [pcm] delivers interleaved 32-bit float frames at [sampleRate] with
/// [channels] channels, roughly every 20 ms. Gaps where the system delivers
/// nothing (some backends go quiet during silence) are filled with zeros, so
/// the stream keeps real-time pace.
class SystemAudioCapture {
  SystemAudioCapture._(this.sampleRate, this.channels) {
    _buffer = malloc<Float>(_maxFrames * channels);
    _timer = Timer.periodic(const Duration(milliseconds: 20), (_) => _poll());
  }

  static bool get isSupported =>
      Platform.isLinux || Platform.isWindows || Platform.isMacOS;

  /// Starts capturing. Throws a [SystemAudioCaptureException] on failure.
  static SystemAudioCapture start() {
    if (_native.start() != 0) {
      throw SystemAudioCaptureException(
        _native.lastError().cast<Utf8>().toDartString(),
      );
    }
    return SystemAudioCapture._(_native.sampleRate(), _native.channels());
  }

  final int sampleRate;
  final int channels;

  Stream<Float32List> get pcm => _controller.stream;

  static const _maxFrames = 24000; // 0.5 s at 48 kHz per poll, at most
  static const _silenceAfter = Duration(milliseconds: 100);

  final _controller = StreamController<Float32List>();
  final _clock = Stopwatch()..start();
  late final Pointer<Float> _buffer;
  late final Timer _timer;
  Duration _lastAudio = Duration.zero;

  void _poll() {
    final frames = _native.read(_buffer, _maxFrames);
    final now = _clock.elapsed;
    if (frames > 0) {
      _lastAudio = now;
      _controller.add(
        Float32List.fromList(_buffer.asTypedList(frames * channels)),
      );
    } else if (now - _lastAudio > _silenceAfter) {
      final gap = (now - _lastAudio).inMicroseconds * sampleRate ~/ 1000000;
      _lastAudio = now;
      _controller.add(Float32List(gap * channels));
    }
  }

  /// Stops capturing and closes [pcm].
  Future<void> stop() async {
    _timer.cancel();
    _native.stop();
    malloc.free(_buffer);
    await _controller.close();
  }
}

class SystemAudioCaptureException implements Exception {
  SystemAudioCaptureException(this.message);
  final String message;
  @override
  String toString() => message;
}

final _native = _Native(
  Platform.isMacOS
      ? DynamicLibrary.open(
          'system_audio_capture.framework/system_audio_capture',
        )
      : Platform.isWindows
      ? DynamicLibrary.open('system_audio_capture.dll')
      : DynamicLibrary.open('libsystem_audio_capture.so'),
);

class _Native {
  _Native(DynamicLibrary lib)
    : start = lib.lookupFunction<Int32 Function(), int Function()>('sac_start'),
      stop = lib.lookupFunction<Void Function(), void Function()>('sac_stop'),
      sampleRate = lib.lookupFunction<Int32 Function(), int Function()>(
        'sac_sample_rate',
      ),
      channels = lib.lookupFunction<Int32 Function(), int Function()>(
        'sac_channels',
      ),
      read = lib
          .lookupFunction<
            Int32 Function(Pointer<Float>, Int32),
            int Function(Pointer<Float>, int)
          >('sac_read'),
      lastError = lib
          .lookupFunction<Pointer<Char> Function(), Pointer<Char> Function()>(
            'sac_last_error',
          );

  final int Function() start;
  final void Function() stop;
  final int Function() sampleRate;
  final int Function() channels;
  final int Function(Pointer<Float>, int) read;
  final Pointer<Char> Function() lastError;
}
