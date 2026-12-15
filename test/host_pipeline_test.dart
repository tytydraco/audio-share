// Runs the real encoder and server against a system ffmpeg binary, the same
// arguments ffmpeg_kit receives in the app.
@TestOn('linux || mac-os')
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:audio_share/host/encoder.dart';
import 'package:audio_share/host/stream_server.dart';
import 'package:flutter_test/flutter_test.dart';

Future<FfmpegJob> processRunner(List<String> args) async =>
    _ProcessJob(await Process.start('ffmpeg', args));

class _ProcessJob implements FfmpegJob {
  _ProcessJob(this._process) {
    final errors = StringBuffer();
    _process.stderr.transform(SystemEncoding().decoder).listen(errors.write);
    done = _process.exitCode.then(
      (code) => code == 0 || _cancelled ? null : errors.toString(),
    );
  }
  final Process _process;
  var _cancelled = false;
  @override
  late final Future<String?> done;
  @override
  Future<void> cancel() async {
    _cancelled = true;
    _process.kill();
  }
}

/// Decodes [seconds] of a stream with ffmpeg and returns its stderr summary.
Future<ProcessResult> decode(String url, double seconds) => Process.run(
  'ffmpeg',
  ['-hide_banner', '-i', url, '-t', '$seconds', '-f', 'null', '-'],
);

void main() {
  test('late listeners decode both live streams', () async {
    final encoder = await Encoder.start(
      sampleRate: 48000,
      channels: 2,
      run: processRunner,
    );
    final server = await StreamServer.start(
      port: 0,
      opus: encoder.opus,
      mp3: encoder.mp3,
    );

    // Feed a 440 Hz tone in real time, 20 ms at a time.
    var frame = 0;
    final timer = Timer.periodic(const Duration(milliseconds: 20), (_) {
      final pcm = Float32List(960 * 2);
      for (var i = 0; i < 960; i++, frame++) {
        pcm[2 * i] = pcm[2 * i + 1] = 0.3 * sin(2 * pi * 440 * frame / 48000);
      }
      encoder.add(pcm);
    });

    // Join well after the stream started, like a real late listener.
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    final base = 'http://127.0.0.1:${server.port}';
    final counts = <int>[];
    final sub = server.listenerChanges.listen((l) => counts.add(l.length));
    final results = await Future.wait([
      decode('$base/live', 1.5),
      decode('$base/live.mp3', 1.5),
    ]);
    for (final r in results) {
      expect(r.exitCode, 0, reason: r.stderr as String);
      expect(r.stderr, contains('Audio:'));
    }
    expect(results[0].stderr, contains('opus'));
    expect(results[1].stderr, contains('mp3'));
    expect(counts, contains(2));

    final page = await HttpClient()
        .getUrl(Uri.parse(base))
        .then((r) => r.close());
    expect(page.statusCode, 200);

    timer.cancel();
    await sub.cancel();
    await server.stop();
    await encoder.stop();
    expect(await encoder.done, isNull);
  }, timeout: const Timeout(Duration(seconds: 30)));
}
