// Needs a D-Bus session bus: run under `dbus-run-session -- flutter test`.
@TestOn('linux')
library;

import 'dart:io';

import 'package:audio_stream/audio_stream.dart';
import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:now_playing/src/linux.dart';

/// A minimal MPRIS player, like Spotify or a browser would expose.
class FakePlayer extends DBusObject {
  FakePlayer() : super(DBusObjectPath('/org/mpris/MediaPlayer2'));

  var status = 'Playing';

  @override
  Future<DBusMethodResponse> getAllProperties(String interface) async =>
      DBusGetAllPropertiesResponse({
        'PlaybackStatus': DBusString(status),
        'Metadata': DBusDict.stringVariant({
          'xesam:title': const DBusString('Song A'),
          'xesam:artist': DBusArray.string(['Band', 'Guest']),
        }),
      });
}

void main() {
  final hasBus = Platform.environment['DBUS_SESSION_BUS_ADDRESS'] != null;

  test('reads the playing MPRIS player', () async {
    final bus = DBusClient.session();
    final player = FakePlayer();
    await bus.requestName('org.mpris.MediaPlayer2.fake');
    await bus.registerObject(player);

    expect(
      await mprisSong(),
      const Song(title: 'Song A', artist: 'Band, Guest'),
    );
    player.status = 'Paused';
    expect(await mprisSong(), isNull);
    await bus.close();
  }, skip: hasBus ? false : 'no D-Bus session bus');
}
