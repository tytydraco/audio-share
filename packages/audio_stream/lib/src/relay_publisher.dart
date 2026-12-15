import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'ogg_pages.dart';

/// Pushes a broadcast to a relay server over outgoing connections only, so
/// the host never needs an open port.
///
/// Each stream is one long HTTP upload to `<room>/publish/opus` or
/// `<room>/publish/mp3`. A dropped upload is retried every 2 seconds; the Ogg
/// header pages are resent first so listeners can keep decoding.
class RelayPublisher {
  RelayPublisher({
    required this.room,
    required Stream<Uint8List> opus,
    required Stream<Uint8List> mp3,
  }) {
    _opus = _Upload(room.resolve('publish/opus'), _client, _failed);
    _mp3 = _Upload(room.resolve('publish/mp3'), _client, _failed);
    final pager = OggPageSplitter();
    _subscriptions = [
      opus.listen((bytes) {
        for (final page in pager.add(bytes)) {
          if (_inHeader && page.granule == 0) {
            _opus.header.add(page.bytes);
          } else {
            _inHeader = false;
          }
          _opus.send(page.bytes);
        }
      }),
      mp3.listen(_mp3.send),
    ];
    _status = Timer.periodic(const Duration(seconds: 3), (_) => _poll());
  }

  /// The room's base URL, ending in `/`, such as
  /// `https://live.example.com/myroom/`.
  final Uri room;

  final _client = HttpClient()..idleTimeout = const Duration(seconds: 30);
  late final _Upload _opus;
  late final _Upload _mp3;
  late final List<StreamSubscription<Uint8List>> _subscriptions;
  late final Timer _status;
  bool _inHeader = true;
  final _listeners = StreamController<int>.broadcast();
  final _errors = StreamController<String>.broadcast();

  /// The room's listener count, refreshed every few seconds.
  Stream<int> get listenerCounts => _listeners.stream;

  /// A message each time the relay rejects an upload or can't be reached.
  Stream<String> get errors => _errors.stream;

  void _failed(String message) {
    if (!_errors.isClosed) _errors.add(message);
  }

  Future<void> _poll() async {
    try {
      final response = await (await _client.getUrl(
        room.resolve('status'),
      )).close().timeout(const Duration(seconds: 3));
      if (response.statusCode != 200) return await response.drain<void>();
      final json = await response.transform(utf8.decoder).join();
      final count = (jsonDecode(json) as Map)['listeners'];
      if (count is int && !_listeners.isClosed) _listeners.add(count);
    } on Object {
      // Uploads report connection problems; the count just waits.
    }
  }

  Future<void> stop() async {
    _status.cancel();
    for (final s in _subscriptions) {
      await s.cancel();
    }
    _opus.stop();
    _mp3.stop();
    _client.close(force: true);
    await _listeners.close();
    await _errors.close();
  }
}

/// One long-running upload that reconnects when it drops.
class _Upload {
  _Upload(this._url, this._client, this._onError) {
    _connect();
  }

  final Uri _url;
  final HttpClient _client;
  final void Function(String) _onError;

  /// Sent at the start of every connection.
  final header = BytesBuilder();
  HttpClientRequest? _request;
  bool _stopped = false;

  void send(Uint8List bytes) => _request?.add(bytes);

  Future<void> _connect() async {
    if (_stopped) return;
    try {
      final request = await _client.postUrl(_url);
      request
        ..bufferOutput = false
        ..headers.chunkedTransferEncoding = true
        ..headers.contentType = ContentType.binary;
      if (header.isNotEmpty) request.add(header.toBytes());
      _request = request;
      // The relay answers only when it ends or refuses the upload.
      final response = await request.done;
      _request = null;
      final reason = await response.transform(utf8.decoder).join();
      if (!_stopped) {
        _onError(reason.isEmpty ? 'Relay closed the stream' : reason);
      }
    } on Object catch (e) {
      _request = null;
      if (!_stopped) _onError('Can\'t reach the relay: ${_describe(e)}');
    }
    if (!_stopped) Timer(const Duration(seconds: 2), _connect);
  }

  static String _describe(Object e) => switch (e) {
    SocketException(:final message, :final osError) =>
      osError?.message ?? message,
    HttpException(:final message) => message,
    _ => '$e',
  };

  void stop() {
    _stopped = true;
    _request?.abort();
    _request = null;
  }
}
