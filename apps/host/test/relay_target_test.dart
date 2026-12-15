import 'package:audio_stream/address.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:radio_host/broadcaster.dart';

void main() {
  test('relay address leads listeners to the same stream', () {
    final target = RelayTarget(' ssh.tytydraco.xyz ', 8080);
    expect(target.url.toString(), 'http://ssh.tytydraco.xyz:8080/');
    expect(target.address, 'ssh.tytydraco.xyz:8080');
    expect(streamUrl(target.address), 'http://ssh.tytydraco.xyz:8080/live');
  });
}
