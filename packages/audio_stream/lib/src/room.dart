import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'ogg_pages.dart';

/// One broadcast: an Ogg Opus and an MP3 stream, fanned out to listeners.
///
/// Paths, relative to wherever the room is mounted:
/// * `live`     Ogg Opus, used by the app and modern browsers.
/// * `live.mp3` MP3, for Safari, VLC and anything else.
/// * `status`   `{"listeners": n}`.
/// * (empty)    a tiny web page with a player.
///
/// New listeners start at the live edge. Listeners that fall too far behind
/// are disconnected rather than buffered, so memory use stays flat.
class Room {
  late final _opus = _OggChannel(_changed);
  late final _mp3 = _Channel(_changed);
  var _pager = OggPageSplitter();
  final _listeners = StreamController<int>.broadcast();

  /// Number of connected listeners across both streams.
  int get listenerCount => _opus.count + _mp3.count;

  /// Emits [listenerCount] whenever it changes.
  Stream<int> get listenerCounts => _listeners.stream;

  void addOpus(Uint8List bytes) {
    for (final page in _pager.add(bytes)) {
      _opus.addPage(page);
    }
  }

  /// Call when a new Opus upload begins, so a partial page left by a dropped
  /// one is discarded. The uploader resends the header pages, which are
  /// ignored if this room already has them.
  void restartOpus() => _pager = OggPageSplitter();

  void addMp3(Uint8List bytes) => _mp3.broadcast(bytes);

  /// Answers a listener's request for [path]. Returns false for unknown paths
  /// without touching the response.
  Future<bool> serve(HttpRequest request, String path) async {
    final response = request.response
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-cache, no-store')
      ..headers.set(HttpHeaders.accessControlAllowOriginHeader, '*');
    final channel = switch (path) {
      'live' || 'live.opus' || 'live.ogg' => _opus,
      'live.mp3' => _mp3,
      _ => null,
    };
    if (channel != null) {
      // A raw body that runs until the connection closes, like a radio stream.
      response
        ..persistentConnection = false
        ..headers.chunkedTransferEncoding = false
        ..headers.contentType = channel == _opus
            ? ContentType('audio', 'ogg')
            : ContentType('audio', 'mpeg');
      try {
        channel.add(await response.detachSocket());
      } on Object {
        // The listener left before the stream started.
      }
      return true;
    }
    switch (path) {
      case 'status':
        response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'listeners': listenerCount}));
      case '':
        response
          ..headers.contentType = ContentType.html
          ..write(_page);
      default:
        return false;
    }
    await response.close();
    return true;
  }

  /// Disconnects every listener.
  Future<void> close() async {
    _opus.closeAll();
    _mp3.closeAll();
    await _listeners.close();
  }

  void _changed() {
    if (!_listeners.isClosed) _listeners.add(listenerCount);
  }
}

/// Fans one stream out to many sockets.
class _Channel {
  _Channel(this._onChange);

  final void Function() _onChange;
  final _clients = <_Client>{};

  int get count => _clients.length;

  /// Bytes every new listener needs before joining mid-stream.
  Uint8List get header => Uint8List(0);

  void add(Socket socket) {
    final client = _Client(socket, _remove);
    if (header.isNotEmpty) client.send(header);
    _clients.add(client);
    _onChange();
  }

  void _remove(_Client client) {
    if (_clients.remove(client)) _onChange();
  }

  void broadcast(Uint8List bytes) {
    for (final client in _clients.toList()) {
      client.send(bytes);
    }
  }

  void closeAll() {
    for (final client in _clients.toList()) {
      client.close();
    }
  }
}

/// An Ogg Opus channel: keeps the header pages so late joiners can decode.
class _OggChannel extends _Channel {
  _OggChannel(super.onChange);

  final _headerPages = BytesBuilder();
  Uint8List _header = Uint8List(0);
  bool _inHeader = true;

  @override
  Uint8List get header => _header;

  void addPage(OggPage page) {
    if (page.granule == 0) {
      if (!_inHeader) return; // a resent header after a reconnect
      _headerPages.add(page.bytes);
      _header = _headerPages.toBytes();
    } else {
      _inHeader = false;
    }
    broadcast(page.bytes);
  }
}

class _Client {
  _Client(this._socket, this._onClose) {
    _socket.setOption(SocketOption.tcpNoDelay, true);
    // Listening to the input side is how a disconnect is noticed.
    _socket.listen(null, onDone: close, onError: (_) => close());
  }

  /// About 6 s of 320 kbps audio; past this the listener is too slow.
  static const _maxBacklog = 256 * 1024;

  final Socket _socket;
  final void Function(_Client) _onClose;
  final _backlog = BytesBuilder(copy: false);
  bool _flushing = false;
  bool _closed = false;

  void send(Uint8List bytes) {
    if (_closed) return;
    if (!_flushing) return _write(bytes);
    _backlog.add(bytes);
    if (_backlog.length > _maxBacklog) close();
  }

  void _write(Uint8List bytes) {
    _socket.add(bytes);
    _flushing = true;
    _socket.flush().then((_) {
      _flushing = false;
      if (_backlog.isNotEmpty && !_closed) _write(_backlog.takeBytes());
    }, onError: (_) => close());
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _socket.destroy();
    _onClose(this);
  }
}

// Relative links, so the page works at `/` and under a relay's `/<room>/`.
const _page = '''<!doctype html>
<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>Audio Share</title>
<style>body{font:16px system-ui;background:#111;color:#eee;display:grid;place-items:center;height:100vh;margin:0}
audio{width:min(90vw,420px)}a{color:#8cf}</style></head>
<body><main><h1>Audio Share</h1>
<audio controls autoplay src="live.mp3"></audio>
<p>Stream links: <a href="live.mp3">MP3 320k</a> · <a href="live">Opus 192k</a></p>
</main></body></html>''';
