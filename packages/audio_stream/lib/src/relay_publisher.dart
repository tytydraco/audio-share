import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../song.dart';
import 'listener.dart';
import 'ogg_pages.dart';

/// Pushes a broadcast to a relay server over outgoing connections only, so
/// the host never needs an open port.
///
/// Each stream is one long HTTP upload to `publish/opus` or `publish/mp3`
/// on the relay. A dropped upload is retried every 2 seconds; the Ogg
/// header pages are resent first so listeners can keep decoding.
class RelayPublisher {
  RelayPublisher({
    required this.relay,
    required Stream<Uint8List> opus,
    required Stream<Uint8List> mp3,
  }) {
    _opus = _Upload(relay.resolve('publish/opus'), _client, _failed);
    _mp3 = _Upload(relay.resolve('publish/mp3'), _client, _failed);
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

  /// The relay's base URL, ending in `/`, such as `http://relay.example.com:8080/`.
  final Uri relay;

  final _client = HttpClient()..idleTimeout = const Duration(seconds: 30);
  late final _Upload _opus;
  late final _Upload _mp3;
  late final List<StreamSubscription<Uint8List>> _subscriptions;
  late final Timer _status;
  bool _inHeader = true;
  final _listeners = StreamController<List<ListenerInfo>>.broadcast();
  final _errors = StreamController<String>.broadcast();

  /// Who is listening on the relay, refreshed every few seconds.
  Stream<List<ListenerInfo>> get listenerChanges => _listeners.stream;

  /// What the host is playing. Sent to the relay on every change, and again
  /// whenever the relay's copy differs, such as after it restarts.
  Song? get song => _song;
  set song(Song? value) {
    if (value == _song) return;
    _song = value;
    _sendSong();
  }

  Song? _song;

  Future<void> _sendSong() async {
    try {
      final request = await _client.postUrl(relay.resolve('publish/song'));
      request
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(_song?.toJson()));
      await (await request.close().timeout(
        const Duration(seconds: 3),
      )).drain<void>();
    } on Object {
      // Retried by the next status check.
    }
  }

  /// A message each time the relay rejects an upload or can't be reached.
  Stream<String> get errors => _errors.stream;

  void _failed(String message) {
    if (!_errors.isClosed) _errors.add(message);
  }

  Future<void> _poll() async {
    try {
      final response = await (await _client.getUrl(
        relay.resolve('status'),
      )).close().timeout(const Duration(seconds: 3));
      if (response.statusCode != 200) return await response.drain<void>();
      final json = await response.transform(utf8.decoder).join();
      final status = jsonDecode(json) as Map;
      if (Song.fromJson(status['song']) != _song) unawaited(_sendSong());
      final list = status['listeners'];
      if (list is List && !_listeners.isClosed) {
        _listeners.add([
          for (final l in list)
            ListenerInfo.fromJson(l as Map<String, Object?>),
        ]);
      }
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
