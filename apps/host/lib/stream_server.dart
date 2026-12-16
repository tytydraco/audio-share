import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_stream/audio_stream.dart';

/// Serves one broadcast directly from this computer, on one port.
///
/// See [Room] for the paths; here they sit at the root, such as `/live`.
class StreamServer {
  StreamServer._(this._http, Stream<Uint8List> opus, Stream<Uint8List> mp3) {
    _subscriptions = [opus.listen(_room.addOpus), mp3.listen(_room.addMp3)];
    _http.listen((request) async {
      if (!await _room.serve(request, request.uri.path.substring(1))) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      }
    });
  }

  static Future<StreamServer> start({
    required int port,
    required Stream<Uint8List> opus,
    required Stream<Uint8List> mp3,
  }) async {
    final http = await HttpServer.bind(InternetAddress.anyIPv4, port);
    return StreamServer._(http, opus, mp3);
  }

  final HttpServer _http;
  final _room = Room();
  late final List<StreamSubscription<Uint8List>> _subscriptions;

  int get port => _http.port;

  /// What the host is playing, shown to listeners.
  set song(Song? value) => _room.song = value;

  /// Emits who is listening whenever someone joins or leaves.
  Stream<List<ListenerInfo>> get listenerChanges => _room.listenerChanges;

  Future<void> stop() async {
    for (final s in _subscriptions) {
      await s.cancel();
    }
    await _room.close();
    await _http.close(force: true);
  }
}
