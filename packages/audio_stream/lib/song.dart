/// No dart:io, so web listeners can import it on its own.
library;

/// What the host is playing, shown to listeners.
class Song {
  const Song({required this.title, this.artist = ''});

  final String title;
  final String artist;

  /// Such as `Artist – Title`, or just the title.
  String get label => artist.isEmpty ? title : '$artist – $title';

  Map<String, Object?> toJson() => {'title': title, 'artist': artist};

  /// Null for anything that isn't a song with a title.
  static Song? fromJson(Object? json) => switch (json) {
    {'title': final String title} when title.trim().isNotEmpty => Song(
      title: title.trim(),
      artist: switch (json['artist']) {
        final String a => a.trim(),
        _ => '',
      },
    ),
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is Song && other.title == title && other.artist == artist;

  @override
  int get hashCode => Object.hash(title, artist);

  @override
  String toString() => label;
}
