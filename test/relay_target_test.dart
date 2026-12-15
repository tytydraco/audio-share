import 'package:audio_share/host/broadcaster.dart';
import 'package:audio_share/listen/sync_player.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('relay address leads listeners to the same stream', () {
    final target = RelayTarget(' ssh.tytydraco.xyz ', 8080);
    expect(target.url.toString(), 'http://ssh.tytydraco.xyz:8080/');
    expect(target.address, 'ssh.tytydraco.xyz:8080');
    expect(
      SyncPlayer.streamUrl(target.address),
      'http://ssh.tytydraco.xyz:8080/live',
    );
  });
}
