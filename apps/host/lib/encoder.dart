import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// Starts ffmpeg with [args]. The app uses ffmpeg_kit; tests use a binary.
typedef FfmpegRunner = Future<FfmpegJob> Function(List<String> args);

/// A running ffmpeg command.
abstract interface class FfmpegJob {
  /// Completes when ffmpeg exits: null if it ended cleanly or was cancelled,
  /// otherwise a short description of the failure.
  Future<String?> get done;

  Future<void> cancel();
}

/// Encodes live PCM into Ogg Opus 192 kbps and MP3 320 kbps in one ffmpeg run.
///
/// PCM goes in and both encoded streams come out over loopback TCP, which
/// behaves the same with ffmpeg_kit on Linux, Windows and macOS.
class Encoder {
  Encoder._(this._job, this._servers, Socket input) : _input = input {
    _servers[1].first.then((s) => s.listen(_opus.add, onDone: _opus.close));
    _servers[2].first.then((s) => s.listen(_mp3.add, onDone: _mp3.close));
  }

  static const opusBitrate = '192k';
  static const mp3Bitrate = '320k';

  static Future<Encoder> start({
    required int sampleRate,
    required int channels,
    required FfmpegRunner run,
  }) async {
    final servers = [
      for (var i = 0; i < 3; i++)
        await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    ];
    String url(ServerSocket s) => 'tcp://127.0.0.1:${s.port}';
    final job = await run([
      '-hide_banner', '-nostdin', '-loglevel', 'error',
      // Input: raw interleaved float PCM.
      '-f', 'f32le', '-ar', '$sampleRate', '-ac', '$channels',
      '-i', url(servers[0]),
      // Output 1: Ogg Opus in 40 ms pages, so audio leaves as soon as it's encoded.
      '-map', '0:a', '-c:a', 'libopus', '-b:a', opusBitrate,
      '-application', 'audio', '-frame_duration', '20', '-ar', '48000',
      '-page_duration', '40000', '-flush_packets', '1',
      '-f', 'ogg', url(servers[1]),
      // Output 2: constant-bitrate MP3 for browsers and generic players.
      '-map', '0:a', '-c:a', 'libmp3lame', '-b:a', mp3Bitrate, '-ar', '48000',
      '-write_xing', '0', '-id3v2_version', '0', '-flush_packets', '1',
      '-f', 'mp3', url(servers[2]),
    ]);
    try {
      final input = await servers[0].first.timeout(const Duration(seconds: 10));
      input.setOption(SocketOption.tcpNoDelay, true);
      return Encoder._(job, servers, input);
    } catch (_) {
      await job.cancel();
      for (final s in servers) {
        await s.close();
      }
      throw StateError(
        await job.done.timeout(
              const Duration(seconds: 2),
              onTimeout: () => null,
            ) ??
            'ffmpeg did not start',
      );
    }
  }

  final FfmpegJob _job;
  final List<ServerSocket> _servers;
  final Socket _input;
  final _opus = StreamController<Uint8List>();
  final _mp3 = StreamController<Uint8List>();

  /// Ogg Opus bytes, as ffmpeg writes them.
  Stream<Uint8List> get opus => _opus.stream;

  /// MP3 bytes, as ffmpeg writes them.
  Stream<Uint8List> get mp3 => _mp3.stream;

  /// Completes when ffmpeg exits; see [FfmpegJob.done].
  Future<String?> get done => _job.done;

  void add(Float32List pcm) =>
      _input.add(pcm.buffer.asUint8List(pcm.offsetInBytes, pcm.lengthInBytes));

  Future<void> stop() async {
    _input.destroy();
    await _job.cancel();
    for (final s in _servers) {
      await s.close();
    }
  }
}
