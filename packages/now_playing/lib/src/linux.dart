import 'package:audio_stream/audio_stream.dart';
import 'package:dbus/dbus.dart';

DBusClient? _bus;

/// The first MPRIS player that is playing and reports a title.
Future<Song?> mprisSong() async {
  final bus = _bus ??= DBusClient.session();
  for (final name in await bus.listNames()) {
    if (!name.startsWith('org.mpris.MediaPlayer2.')) continue;
    final player = DBusRemoteObject(
      bus,
      name: name,
      path: DBusObjectPath('/org/mpris/MediaPlayer2'),
    );
    try {
      final props = await player.getAllProperties(
        'org.mpris.MediaPlayer2.Player',
      );
      if (props['PlaybackStatus']?.asString() != 'Playing') continue;
      final meta = props['Metadata']?.asStringVariantDict() ?? const {};
      final song = Song.fromJson({
        'title': meta['xesam:title']?.asString(),
        'artist': meta['xesam:artist']?.asStringArray().join(', '),
      });
      if (song != null) return song;
    } on Object {
      // A player that doesn't answer properly; try the next.
    }
  }
  return null;
}
