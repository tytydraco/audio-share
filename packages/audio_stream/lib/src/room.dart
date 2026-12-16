import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'listener.dart';
import '../song.dart';
import 'ogg_pages.dart';

/// One broadcast: an Ogg Opus and an MP3 stream, fanned out to listeners.
///
/// Paths, relative to wherever the room is mounted:
/// * `live`     Ogg Opus, used by the app and modern browsers.
/// * `live.mp3` MP3, for older Safari, VLC and anything else.
/// * `status`   `{"live": bool, "count": n, "listeners": [...], "song": ...}`,
///   see [ListenerInfo] and [Song].
/// * (empty)    a tiny web page with a player.
///
/// New listeners start at the live edge. Listeners that fall too far behind
/// are disconnected rather than buffered, so memory use stays flat.
class Room {
  /// A room with [live] false only serves the page and status, which tell
  /// visitors that nobody is broadcasting.
  Room({this.live = true});

  final bool live;

  /// What the host is playing, if known.
  Song? song;
  late final _opus = _OggChannel(_changed);
  late final _mp3 = _Channel(_changed);
  var _pager = OggPageSplitter();
  final _changes = StreamController<List<ListenerInfo>>.broadcast();

  /// Everyone connected to either stream, earliest first.
  List<ListenerInfo> get listeners =>
      [..._opus.listeners, ..._mp3.listeners]
        ..sort((a, b) => a.since.compareTo(b.since));

  /// Emits [listeners] whenever someone joins or leaves.
  Stream<List<ListenerInfo>> get listenerChanges => _changes.stream;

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
      final listener = ListenerInfo(
        address: request.connectionInfo?.remoteAddress.address ?? '',
        device: ListenerInfo.describe(request.headers.value('user-agent')),
        format: channel == _opus ? 'Opus' : 'MP3',
        since: DateTime.now(),
      );
      // A raw body that runs until the connection closes, like a radio stream.
      response
        ..persistentConnection = false
        ..headers.chunkedTransferEncoding = false
        ..headers.contentType = channel == _opus
            ? ContentType('audio', 'ogg')
            : ContentType('audio', 'mpeg');
      try {
        channel.add(await response.detachSocket(), listener);
      } on Object {
        // The listener left before the stream started.
      }
      return true;
    }
    switch (path) {
      case 'status':
        response
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'live': live,
              'count': listeners.length,
              'listeners': [for (final l in listeners) l.toJson()],
              'song': song?.toJson(),
            }),
          );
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
    await _changes.close();
  }

  void _changed() {
    if (!_changes.isClosed) _changes.add(listeners);
  }
}

/// Fans one stream out to many sockets.
class _Channel {
  _Channel(this._onChange);

  final void Function() _onChange;
  final _clients = <_Client>{};

  Iterable<ListenerInfo> get listeners => _clients.map((c) => c.listener);

  /// Bytes every new listener needs before joining mid-stream.
  Uint8List get header => Uint8List(0);

  void add(Socket socket, ListenerInfo listener) {
    final client = _Client(socket, listener, _remove);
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
  _Client(this._socket, this.listener, this._onClose) {
    _socket.setOption(SocketOption.tcpNoDelay, true);
    // Listening to the input side is how a disconnect is noticed.
    _socket.listen(null, onDone: close, onError: (_) => close());
  }

  /// About 6 s of 320 kbps audio; past this the listener is too slow.
  static const _maxBacklog = 256 * 1024;

  final Socket _socket;
  final ListenerInfo listener;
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

// The listener page. A plain <audio> element keeps playing with the screen off on
// iOS and Android; Media Session adds lock-screen controls, and the script
// reconnects at the live edge after any drop.
const _page = r'''<!doctype html>
<html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="theme-color" content="#111">
<title>Audio Share</title>
<style>
body{font:16px system-ui;background:#111;color:#eee;display:grid;place-items:center;min-height:100vh;margin:0;text-align:center}
#air{font-weight:600;color:#888}#air.on{color:#2a9d8f}#song{color:#eee;font-size:18px;min-height:1.4em}
button{font:600 20px system-ui;width:min(80vw,320px);padding:18px;border:0;border-radius:999px;background:#2a9d8f;color:#fff}
p{color:#aaa}a{color:#8cf}
</style></head>
<body><main>
<h1>Audio Share</h1>
<p id="air">Checking…</p>
<p id="song"></p>
<button id="play">Listen</button>
<p id="status">Tap Listen to start. You can lock your phone while listening.</p>
<p><small>Stream links: <a href="live">Opus 192k</a> · <a href="live.mp3">MP3 320k</a></small></p>
<audio id="audio" preload="none" playsinline></audio>
</main>
<script>
const audio = document.getElementById('audio');
const button = document.getElementById('play');
const status = document.getElementById('status');
const air = document.getElementById('air');
const songText = document.getElementById('song');
let listening = false, retry = 0, lastTime = -1, onAir = false, played = false;

// Opus where the browser plays it (smaller and better), MP3 otherwise.
let stream = audio.canPlayType('audio/ogg; codecs=opus') ? 'live' : 'live.mp3';

// Speed changes resample instead of time-stretching: a brief, slight pitch
// shift is far less noticeable than the choppiness of stretching music.
audio.preservesPitch = false;

function show(text) { status.textContent = text; }

// A fresh request always starts at the live edge.
function start() {
  listening = true;
  recent = [];
  button.textContent = 'Stop';
  clearTimeout(retry);
  audio.src = stream + '?t=' + Date.now();
  // Play right away, as browsers only allow it straight after a tap, then
  // hold until some audio is in hand so playback doesn't stall at once.
  audio.play().then(() => {
    audio.pause();
    fill();
  }, (e) => {
    if (e.name !== 'NotAllowedError') return reconnect(); // host not live yet
    stop(); // the browser wants a tap first
    show('Tap Listen to start.');
  });
  show('Connecting…');
}

function stop() {
  listening = false;
  button.textContent = 'Listen';
  clearTimeout(retry);
  audio.pause();
  audio.removeAttribute('src');
  audio.load();
}

function reconnect() {
  if (!listening) return;
  show(onAir ? 'Reconnecting…' : 'Waiting for the broadcast to start…');
  clearTimeout(retry);
  retry = setTimeout(start, 2000);
}

// Show whether someone is broadcasting. An unreachable host counts as off air.
async function checkAir() {
  let s = {live: false, count: 0};
  try { s = await (await fetch('status', {cache: 'no-store'})).json(); } catch {}
  onAir = s.live;
  showSong(s.live ? s.song : null);
  air.className = onAir ? 'on' : '';
  air.textContent = onAir
    ? '● Live · ' + s.count + ' listening'
    : 'Nobody is broadcasting right now.';
}
checkAir();
setInterval(checkAir, 3000);

// Song changes show up when listeners hear them, a buffer's length later.
let song = '', songTimer = 0;
function showSong(next) {
  const label = next ? (next.artist ? next.artist + ' – ' : '') + next.title : '';
  if (label === song) return;
  song = label;
  clearTimeout(songTimer);
  songTimer = setTimeout(() => {
    songText.textContent = label ? '♪ ' + label : '';
    if ('mediaSession' in navigator) {
      navigator.mediaSession.metadata = new MediaMetadata({
        title: next ? next.title : 'Audio Share',
        artist: next ? next.artist : 'Live from ' + location.host,
      });
    }
  }, listening ? (target + 0.5) * 1000 : 0);
}

button.onclick = () => listening ? stop() : start();
audio.addEventListener('playing', () => {
  played = true;
  show('Live. You can lock your phone.');
});
audio.addEventListener('error', () => {
  // Opus that never played while the host is live: fall back to MP3.
  if (onAir && !played && stream === 'live') stream = 'live.mp3';
  reconnect();
});
audio.addEventListener('ended', reconnect);

// Restart if playback stops moving, such as after a network change.
setInterval(() => {
  if (listening && !audio.paused && audio.currentTime === lastTime) reconnect();
  lastTime = audio.currentTime;
}, 5000);

function ahead() {
  const b = audio.buffered;
  return b.length ? b.end(b.length - 1) - audio.currentTime : 0;
}

function fill() {
  if (!listening) return;
  if (ahead() >= target) audio.play().catch(reconnect);
  else setTimeout(fill, 100);
}

// Stay near live. Browsers take in a stream about 32 KB at a time (around a
// second of audio), so the buffer saws up and down; judge by its low point
// over the last few seconds, which [target] keeps clear of empty. Skip ahead
// when well behind, nudge the speed for small drift, and start over if far
// behind. Each stall adds a little margin on a shaky connection.
let target = 0.5, recent = [];
audio.addEventListener('waiting', () => {
  if (listening && audio.currentTime > 0) target = Math.min(target + 0.25, 2);
});
setInterval(() => {
  if (!listening || audio.paused || !audio.buffered.length) return;
  recent.push(ahead());
  if (recent.length > 4) recent.shift();
  if (recent.length < 4) return;
  const lag = Math.min(...recent);
  if (lag > target + 3) return start();
  if (lag > target + 1) {
    audio.currentTime += lag - target;
    recent = [];
  } else if (lag > target + 0.2) audio.playbackRate = 1.02;
  else if (lag < target) audio.playbackRate = 1;
}, 1000);

if ('mediaSession' in navigator) {
  navigator.mediaSession.metadata = new MediaMetadata({
    title: 'Audio Share',
    artist: 'Live from ' + location.host,
  });
  navigator.mediaSession.setActionHandler('play', start);
  navigator.mediaSession.setActionHandler('pause', stop);
  navigator.mediaSession.setActionHandler('stop', stop);
}
</script>
</body></html>''';
