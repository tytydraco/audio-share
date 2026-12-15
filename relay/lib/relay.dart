import 'dart:io';

import 'package:audio_stream/audio_stream.dart';

/// Relays broadcasts between hosts and listeners, who both connect out to it.
///
/// * `POST /<room>/publish/opus` and `/publish/mp3`: a host's live uploads.
///   The room exists while at least one upload is running; a second upload
///   of the same stream is refused, so nobody can take over a room.
/// * `GET /<room>/...`: everything a [Room] serves to listeners.
class Relay {
  Relay._(this._server) {
    _server.listen(_handle);
  }

  static Future<Relay> start({
    int port = 8000,
    InternetAddress? address,
  }) async =>
      Relay._(await HttpServer.bind(address ?? InternetAddress.anyIPv4, port));

  final HttpServer _server;
  final _rooms = <String, _LiveRoom>{};

  int get port => _server.port;

  static final _roomName = RegExp(r'^[a-z0-9][a-z0-9_-]{0,31}$');

  Future<void> _handle(HttpRequest request) async {
    final parts = request.uri.pathSegments.where((s) => s.isNotEmpty).toList();
    final name = parts.firstOrNull?.toLowerCase();
    if (name == null || !_roomName.hasMatch(name)) {
      return _reply(request, HttpStatus.notFound, 'Audio Share relay');
    }
    if (parts.length == 3 &&
        parts[1] == 'publish' &&
        request.method == 'POST') {
      return _publish(request, name, parts[2]);
    }
    if (parts.length == 1 && !request.uri.path.endsWith('/')) {
      // The player page uses relative links, so it must live at /<room>/.
      request.response.redirect(request.uri.replace(path: '/$name/'));
      return;
    }
    final room = _rooms[name]?.room;
    if (room == null) {
      return _reply(
        request,
        HttpStatus.notFound,
        'Nobody is broadcasting in "$name" right now.',
      );
    }
    if (!await room.serve(request, parts.length > 1 ? parts[1] : '')) {
      return _reply(request, HttpStatus.notFound, 'Not found');
    }
  }

  Future<void> _publish(HttpRequest request, String name, String kind) async {
    if (kind != 'opus' && kind != 'mp3') {
      return _reply(request, HttpStatus.notFound, 'Unknown stream "$kind"');
    }
    final live = _rooms.putIfAbsent(name, _LiveRoom.new);
    if (!live.uploads.add(kind)) {
      return _reply(
        request,
        HttpStatus.conflict,
        'Room "$name" already has a host.',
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
      if (live.uploads.isEmpty && _rooms[name] == live) {
        _rooms.remove(name);
        await live.room.close();
      }
    }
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
    for (final live in _rooms.values) {
      await live.room.close();
    }
  }
}

class _LiveRoom {
  final room = Room();
  final uploads = <String>{};
}
