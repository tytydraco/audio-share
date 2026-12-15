import 'package:audio_stream/audio_stream.dart';
import 'package:test/test.dart';

void main() {
  final cases = {
    'Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1':
        'iPhone · Safari',
    'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36':
        'Android · Chrome',
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36 Edg/131.0.0.0':
        'Windows · Edge',
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:133.0) Gecko/20100101 Firefox/133.0':
        'Mac · Firefox',
    'AudioShare (Android)': 'Audio Share app · Android',
    'VLC/3.0.21 LibVLC/3.0.21': 'VLC',
    'Lavf/61.7.100': 'FFmpeg',
    null: 'Unknown',
  };
  cases.forEach((ua, expected) {
    test(expected, () => expect(ListenerInfo.describe(ua), expected));
  });

  test('round-trips through JSON', () {
    final l = ListenerInfo(
      address: '23.242.4.60',
      device: 'iPhone · Safari',
      format: 'MP3',
      since: DateTime.utc(2026, 12, 15, 22, 30),
    );
    final back = ListenerInfo.fromJson(l.toJson());
    expect(
      [back.address, back.device, back.format, back.since],
      [l.address, l.device, l.format, l.since],
    );
  });
}
