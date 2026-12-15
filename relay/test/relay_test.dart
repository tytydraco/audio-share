// End to end: a host publishes through the relay with outgoing connections
// only, and late listeners decode both streams. Needs ffmpeg on PATH.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_share_relay/relay.dart';
import 'package:audio_stream/audio_stream.dart';
import 'package:test/test.dart';

/// A live encoder like the app's: a real-time tone as Ogg Opus or MP3.
Future<Process> liveEncoder(List<String> codec) => Process.start('ffmpeg', [
  '-hide_banner',
  '-loglevel',
  'error',
  '-re',
  '-f',
  'lavfi',
  '-i',
  'sine=frequency=440:sample_rate=48000',
  '-ac',
  '2',
  ...codec,
  'pipe:1',
]);

Future<ProcessResult> decode(String url) => Process.run('ffmpeg', [
  '-hide_banner',
  '-i',
  url,
  '-t',
  '1.5',
  '-f',
  'null',
  '-',
]);

Future<HttpClientResponse> get(String url) async {
  final client = HttpClient();
  final request = await client.getUrl(Uri.parse(url));
  request.followRedirects = false;
  return request.close();
}

void main() {
  late Relay relay;
  late String base;
  late List<Process> encoders;
  late RelayPublisher publisher;

  setUp(() async {
    relay = await Relay.start(port: 0, address: InternetAddress.loopbackIPv4);
    base = 'http://127.0.0.1:${relay.port}';
    encoders = [
      await liveEncoder([
        '-c:a',
        'libopus',
        '-b:a',
        '192k',
        '-page_duration',
        '100000',
        '-f',
        'ogg',
      ]),
      await liveEncoder(['-c:a', 'libmp3lame', '-b:a', '320k', '-f', 'mp3']),
    ];
    publisher = RelayPublisher(
      room: Uri.parse('$base/party/'),
      opus: encoders[0].stdout.map(Uint8List.fromList),
      mp3: encoders[1].stdout.map(Uint8List.fromList),
    );
  });

  tearDown(() async {
    await publisher.stop();
    for (final e in encoders) {
      e.kill();
    }
    await relay.close();
  });

  test('late listeners decode both streams through the relay', () async {
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    final counts = <int>[];
    final sub = publisher.listenerCounts.listen(counts.add);
    final results = await Future.wait([
      decode('$base/party/live'),
      decode('$base/party/live.mp3'),
      Future.delayed(const Duration(milliseconds: 3500), () => null),
    ]);
    for (final r in results.whereType<ProcessResult>()) {
      expect(r.exitCode, 0, reason: r.stderr as String);
    }
    expect((results[0] as ProcessResult).stderr, contains('opus'));
    expect((results[1] as ProcessResult).stderr, contains('mp3'));
    expect(counts, contains(2), reason: 'host sees listener count');
    await sub.cancel();
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('rooms: page redirect, unknown room, and no takeover', () async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final redirect = await get('$base/party');
    expect(redirect.statusCode, HttpStatus.movedTemporarily);
    expect(redirect.headers.value('location'), endsWith('/party/'));
    expect((await get('$base/party/')).statusCode, 200);
    expect((await get('$base/nobody/live')).statusCode, 404);

    final intruder = await HttpClient().postUrl(
      Uri.parse('$base/party/publish/opus'),
    );
    intruder.add([1, 2, 3]);
    expect((await intruder.close()).statusCode, HttpStatus.conflict);
  });

  test('room closes when the host stops', () async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect((await get('$base/party/status')).statusCode, 200);
    await publisher.stop();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect((await get('$base/party/status')).statusCode, 404);
  });
}
