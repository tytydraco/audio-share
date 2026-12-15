import 'package:audio_stream/address.dart';
import 'package:test/test.dart';

void main() {
  group('streamUrl', () {
    final cases = {
      '192.168.1.20': 'http://192.168.1.20:8000/live',
      '192.168.1.20:9000': 'http://192.168.1.20:9000/live',
      'mypc': 'http://mypc:8000/live',
      'ssh.tytydraco.xyz:8080': 'http://ssh.tytydraco.xyz:8080/live',
      'ssh.tytydraco.xyz:8080/': 'http://ssh.tytydraco.xyz:8080/live',
      'http://10.0.0.5:8080/live.mp3': 'http://10.0.0.5:8080/live.mp3',
    };
    cases.forEach((input, url) {
      test(input, () => expect(streamUrl(input), url));
    });
    test('MP3', () {
      expect(streamUrl('mypc', mp3: true), 'http://mypc:8000/live.mp3');
    });
  });

  test('pageUrl', () {
    expect(pageUrl('ssh.tytydraco.xyz:8080'), 'http://ssh.tytydraco.xyz:8080/');
    expect(pageUrl('192.168.1.20'), 'http://192.168.1.20:8000/');
    expect(pageUrl('http://10.0.0.5:8080/live.mp3'), 'http://10.0.0.5:8080/');
  });
}
