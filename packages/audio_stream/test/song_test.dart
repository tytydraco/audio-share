import 'package:audio_stream/song.dart';
import 'package:test/test.dart';

void main() {
  test('reads songs and ignores anything without a title', () {
    expect(
      Song.fromJson({'title': ' Song ', 'artist': 'Band'}),
      const Song(title: 'Song', artist: 'Band'),
    );
    expect(Song.fromJson({'title': 'Song'})?.label, 'Song');
    expect(Song.fromJson({'title': ''}), isNull);
    expect(Song.fromJson(null), isNull);
    expect(const Song(title: 'Song', artist: 'Band').label, 'Band – Song');
  });
}
