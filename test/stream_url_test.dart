import 'package:audio_share/listen/sync_player.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final cases = {
    '192.168.1.20': 'http://192.168.1.20:8000/live',
    '192.168.1.20:9000': 'http://192.168.1.20:9000/live',
    'mypc': 'http://mypc:8000/live',
    'live.tytydraco.xyz': 'https://live.tytydraco.xyz/live',
    'live.tytydraco.xyz/': 'https://live.tytydraco.xyz/live',
    'http://10.0.0.5:8080': 'http://10.0.0.5:8080/live',
    'https://relay.example.com/live.mp3': 'https://relay.example.com/live.mp3',
  };
  cases.forEach((input, url) {
    test(input, () => expect(SyncPlayer.streamUrl(input), url));
  });
}
