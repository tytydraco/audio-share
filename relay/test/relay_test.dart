// End to end: a host publishes through the relay with outgoing connections
// only, and late listeners decode both streams. Needs ffmpeg on PATH.
import 'dart:async';
import 'dart:convert';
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

Future<Map<String, Object?>> status(String base) async {
  final body = await (await get('$base/status')).transform(utf8.decoder).join();
  return jsonDecode(body) as Map<String, Object?>;
}

/// Whether the relay's status says someone is broadcasting.
Future<bool> isLive(String base) async => (await status(base))['live'] as bool;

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
      relay: Uri.parse('$base/'),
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
    final seen = <List<ListenerInfo>>[];
    final sub = publisher.listenerChanges.listen(seen.add);
    final results = await Future.wait([
      decode('$base/live'),
      decode('$base/live.mp3'),
      Future.delayed(const Duration(milliseconds: 3500), () => null),
    ]);
    for (final r in results.whereType<ProcessResult>()) {
      expect(r.exitCode, 0, reason: r.stderr as String);
    }
    expect((results[0] as ProcessResult).stderr, contains('opus'));
    expect((results[1] as ProcessResult).stderr, contains('mp3'));
    final both = seen.firstWhere((l) => l.length == 2);
    expect(both.map((l) => l.format), unorderedEquals(['Opus', 'MP3']));
    expect(both.map((l) => l.address), everyElement('127.0.0.1'));
    expect(both.map((l) => l.device), everyElement('FFmpeg'));
    await sub.cancel();
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('one broadcast at a time; the page stays up', () async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect((await get('$base/')).statusCode, 200);
    expect(await isLive(base), isTrue);

    final intruder = await HttpClient().postUrl(
      Uri.parse('$base/publish/opus'),
    );
    intruder.add([1, 2, 3]);
    expect((await intruder.close()).statusCode, HttpStatus.conflict);
  });

  test('the song reaches listeners and clears when the host stops', () async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    publisher.song = const Song(title: 'Song A', artist: 'Band');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(Song.fromJson((await status(base))['song']), publisher.song);

    publisher.song = null;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect((await status(base))['song'], isNull);

    publisher.song = const Song(title: 'Song B');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await publisher.stop();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect((await status(base))['song'], isNull);
  });

  test(
    'listeners get 404 after the host stops, the page still loads',
    () async {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await publisher.stop();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect((await get('$base/live')).statusCode, 404);
      expect((await get('$base/')).statusCode, 200);
      expect(await isLive(base), isFalse);
    },
  );
}
