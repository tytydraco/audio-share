import 'package:audio_share/host/broadcaster.dart';
import 'package:audio_share/listen/sync_player.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final cases = {
    'live.tytydraco.xyz': ('https://live.tytydraco.xyz/', 'live.tytydraco.xyz'),
    'ssh.tytydraco.xyz:8080': (
      'http://ssh.tytydraco.xyz:8080/',
      'ssh.tytydraco.xyz:8080',
    ),
    'http://10.0.0.5:8080': ('http://10.0.0.5:8080/', '10.0.0.5:8080'),
    'https://relay.example.com:8443': (
      'https://relay.example.com:8443/',
      'https://relay.example.com:8443',
    ),
  };
  cases.forEach((server, expected) {
    test(server, () {
      final target = RelayTarget(server);
      expect(target.url.toString(), expected.$1);
      expect(target.address, expected.$2);
      // What the host shows must lead listeners to the same stream.
      expect(SyncPlayer.streamUrl(target.address), '${expected.$1}live');
    });
  });
}
