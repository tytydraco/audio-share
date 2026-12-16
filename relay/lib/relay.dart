import 'dart:convert';
import 'dart:io';

import 'package:audio_stream/audio_stream.dart';

/// Relays one broadcast at a time between a host and its listeners, who all
/// connect out to it, so nobody needs an open port.
///
/// * `POST /publish/opus` and `/publish/mp3`: the host's live uploads. The
///   broadcast exists while at least one upload is running; while it does,
///   any other host is refused.
/// * `POST /publish/song`: what the host is playing, as JSON (see [Song]),
///   or `null`. Only while a broadcast is live.
/// * Everything else, such as `/`, `/live` and `/live.mp3`: what a [Room]
///   serves to listeners. The page at `/` stays up between broadcasts and
///   starts playing again when a host comes back.
class Relay {
  Relay._(this._server) {
    _server.listen(_handle);
  }

  static Future<Relay> start({
    int port = 8080,
    InternetAddress? address,
  }) async =>
      Relay._(await HttpServer.bind(address ?? InternetAddress.anyIPv4, port));

  final HttpServer _server;
  _Broadcast? _live;

  /// Answers the page and status while nobody is broadcasting.
  final _offAir = Room(live: false);

  int get port => _server.port;

  Future<void> _handle(HttpRequest request) async {
    final path = request.uri.path.substring(1);
    if (path.startsWith('publish/') && request.method == 'POST') {
      return _publish(request, path.substring('publish/'.length));
    }
    final live = _live?.room;
    if (live == null && (path == 'live' || path.startsWith('live.'))) {
      return _reply(
        request,
        HttpStatus.notFound,
        'Nobody is broadcasting right now.',
      );
    }
    if (!await (live ?? _offAir).serve(request, path)) {
      return _reply(request, HttpStatus.notFound, 'Not found');
    }
  }

  Future<void> _publish(HttpRequest request, String kind) async {
    if (kind == 'song') return _song(request);
    if (kind != 'opus' && kind != 'mp3') {
      return _reply(request, HttpStatus.notFound, 'Unknown stream "$kind"');
    }
    final live = _live ??= _Broadcast();
    if (!live.uploads.add(kind)) {
      return _reply(
        request,
        HttpStatus.conflict,
        'Someone else is already broadcasting on this relay.',
      );
    }
    if (kind == 'opus') live.room.restartOpus();
    final add = kind == 'opus' ? live.room.addOpus : live.room.addMp3;
    try {
      await for (final bytes in request) {
        add(bytes);
      }
      await _reply(request, HttpStatus.ok, 'Broadcast ended');
    } on Object {
      // The host disconnected.
    } finally {
      live.uploads.remove(kind);
      if (live.uploads.isEmpty && _live == live) {
        _live = null;
        await live.room.close();
      }
    }
  }

  Future<void> _song(HttpRequest request) async {
    final live = _live;
    if (live == null) {
      return _reply(request, HttpStatus.conflict, 'Not broadcasting');
    }
    try {
      final body = await utf8.decoder.bind(request).join();
      live.room.song = Song.fromJson(jsonDecode(body));
    } on FormatException {
      return _reply(request, HttpStatus.badRequest, 'Expected JSON');
    }
    await _reply(request, HttpStatus.ok, 'OK');
  }

  static Future<void> _reply(
    HttpRequest request,
    int status,
    String text,
  ) async {
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.text
      ..write(text);
    await request.response.close();
  }

  Future<void> close() async {
    await _server.close(force: true);
    await _live?.room.close();
    await _offAir.close();
  }
}

class _Broadcast {
  final room = Room();
  final uploads = <String>{};
}
