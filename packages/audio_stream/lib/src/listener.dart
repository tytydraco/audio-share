/// Who is listening: shown to the host.
class ListenerInfo {
  ListenerInfo({
    required this.address,
    required this.device,
    required this.format,
    required this.since,
  });

  factory ListenerInfo.fromJson(Map<String, Object?> json) => ListenerInfo(
    address: json['address'] as String? ?? '',
    device: json['device'] as String? ?? 'Unknown',
    format: json['format'] as String? ?? '',
    since: DateTime.tryParse(json['since'] as String? ?? '') ?? DateTime.now(),
  );

  /// IP address.
  final String address;

  /// Such as `iPhone · Safari` or `Audio Share app · Android`.
  final String device;

  /// `Opus` or `MP3`.
  final String format;

  /// When the listener connected.
  final DateTime since;

  Map<String, Object?> toJson() => {
    'address': address,
    'device': device,
    'format': format,
    'since': since.toUtc().toIso8601String(),
  };

  /// Turns a User-Agent header into a short device and app description.
  static String describe(String? userAgent) {
    final ua = userAgent ?? '';
    if (ua.isEmpty) return 'Unknown';
    final app = RegExp(r'^AudioShare \((\w+)\)').firstMatch(ua);
    if (app != null) return 'Audio Share app · ${app[1]}';
    final os = switch (ua) {
      _ when ua.contains('iPhone') => 'iPhone',
      _ when ua.contains('iPad') => 'iPad',
      _ when ua.contains('Android') => 'Android',
      _ when ua.contains('CrOS') => 'ChromeOS',
      _ when ua.contains('Windows') => 'Windows',
      _ when ua.contains('Macintosh') || ua.contains('Mac OS') => 'Mac',
      _ when ua.contains('Linux') => 'Linux',
      _ => null,
    };
    final client = switch (ua) {
      _ when ua.contains('Edg') => 'Edge',
      _ when ua.contains('OPR') || ua.contains('Opera') => 'Opera',
      _ when ua.contains('SamsungBrowser') => 'Samsung Internet',
      _ when ua.contains('Firefox') || ua.contains('FxiOS') => 'Firefox',
      _ when ua.contains('CriOS') || ua.contains('Chrome') => 'Chrome',
      _ when ua.contains('Safari') => 'Safari',
      _ when ua.contains('VLC') => 'VLC',
      _ when ua.contains('Lavf') => 'FFmpeg',
      _ when ua.contains('mpv') => 'mpv',
      _ => null,
    };
    if (os == null && client == null) {
      return ua.length > 40 ? '${ua.substring(0, 40)}…' : ua;
    }
    return [?os, ?client].join(' · ');
  }
}
