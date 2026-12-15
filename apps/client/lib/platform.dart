/// What differs between the native and web builds: the audio engine and
/// playback with the screen off. Both files offer the same API.
library;

export 'platform/native.dart' if (dart.library.js_interop) 'platform/web.dart';
