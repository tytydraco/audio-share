import 'package:audio_share/listen/sync_player.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final cases = {
    '192.168.1.20': 'http://192.168.1.20:8000/live',
    '192.168.1.20:9000': 'http://192.168.1.20:9000/live',
    'mypc': 'http://mypc:8000/live',
    'live.tytydraco.xyz/abc': 'https://live.tytydraco.xyz/abc/live',
    'live.tytydraco.xyz/abc/': 'https://live.tytydraco.xyz/abc/live',
    'http://10.0.0.5:8080/abc': 'http://10.0.0.5:8080/abc/live',
    'https://relay.example.com/abc/live.mp3':
        'https://relay.example.com/abc/live.mp3',
  };
  cases.forEach((input, url) {
    test(input, () => expect(SyncPlayer.streamUrl(input), url));
  });
}
