/// Turns what someone types, such as `192.168.1.20` or
/// `ssh.tytydraco.xyz:8080`, into broadcast URLs. Plain HTTP and port 8000
/// unless the address says otherwise.
///
/// Pure Dart with no `dart:io`, so web listeners can import it on its own.
library;

/// The stream URL: Ogg Opus at `live`, or MP3 at `live.mp3` when [mp3] is
/// set. An address that already names a stream keeps it.
String streamUrl(String address, {bool mp3 = false}) {
  final uri = _base(address);
  var path = uri.path.replaceAll(RegExp(r'/+$'), '');
  if (!RegExp(r'/live(\.\w+)?$').hasMatch(path)) {
    path = '$path/${mp3 ? 'live.mp3' : 'live'}';
  }
  return uri.replace(path: path).toString();
}

/// The listener web page, for browsers and VLC.
String pageUrl(String address) {
  final uri = _base(address);
  final path = uri.path.replaceAll(RegExp(r'/live(\.\w+)?$'), '');
  return uri.replace(path: path.endsWith('/') ? path : '$path/').toString();
}

Uri _base(String address) {
  final text = address.trim();
  final uri = Uri.parse(text.contains('://') ? text : 'http://$text');
  return !uri.hasPort && uri.scheme == 'http' ? uri.replace(port: 8000) : uri;
}

/// The broadcast's status: whether it's live, who listens, and the song.
String statusUrl(String address) => '${pageUrl(address)}status';
