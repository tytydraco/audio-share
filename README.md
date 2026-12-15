# Audio Share

Broadcast everything your computer is playing to listeners on any device, like
a one-way walkie-talkie. One desktop hosts; phones, tablets, browsers and other
computers listen.

- **Host** (Linux, Windows, macOS 14.2+): captures system audio and serves it on
  one port as Ogg Opus 192 kbps (`/live`) and MP3 320 kbps (`/live.mp3`).
- **Listen** (Android, iOS, Linux, Windows, macOS, web): enter `host:port` and
  press Listen. Every app listener holds the same 1.5 s buffer, so devices
  stay within a fraction of a second of each other.
- **No app?** Open `http://host:port` in any browser, or play
  `http://host:port/live.mp3` in VLC.

## How it works

```
system audio ─► capture (native) ─► ffmpeg_kit ─► HTTP server ─► listeners
                float PCM, 48 kHz   Opus + MP3     one port       media_kit
```

| Part | Code |
|---|---|
| Capture | `packages/system_audio_capture`: miniaudio (PulseAudio/PipeWire monitor on Linux, WASAPI loopback on Windows), Core Audio process tap on macOS |
| Encode | `lib/host/encoder.dart`: one ffmpeg run, PCM in and both streams out over loopback TCP |
| Serve | `lib/host/stream_server.dart`: new listeners join at the live edge; listeners that fall more than about 6 s behind are dropped |
| Listen | `lib/listen/sync_player.dart`: media_kit with buffer-based speed correction and auto-reconnect |

Over the internet, forward the host's port (default 8000, TCP) on your router.
There is no authentication: anyone who can reach the port can listen.

## Building

Install [Flutter](https://docs.flutter.dev/get-started/install) (stable), then:

```sh
flutter pub get
flutter run -d linux     # or windows, macos, android, ios, chrome
```

Platform notes:

- **Linux** needs `clang cmake ninja-build pkg-config libgtk-3-dev
  libjson-glib-dev libmpv-dev` to build, and PulseAudio or PipeWire
  (with pipewire-pulse) to host. x86_64 only for hosting.
- **Windows** needs Visual Studio 2022 with "Desktop development with C++".
  x86_64 only for hosting.
- **macOS** asks for audio-capture permission the first time you start a
  broadcast. Hosting needs macOS 14.2 or later; listening works on 12+.
  macOS charges that permission to the app that *launched* Audio Share: run
  from an IDE or terminal (`flutter run`), it is the IDE or terminal, which
  gets no prompt and is silently denied, so listeners hear only silence. Open
  the built app from Finder (or `open build/macos/Build/Products/Debug/audio_share.app`)
  and click Allow, or add the IDE/terminal under System Settings > Privacy &
  Security > Screen & System Audio Recording > System Audio Recording Only.
- **Web** listeners must load the app over `http://`, since browsers block an
  `http://` stream on an `https://` page. Safari can't play Ogg Opus; use the
  host's own page (`http://host:port`), which plays MP3.

Every push builds all platforms in GitHub Actions; download the builds from
the run's artifacts.

## Tests

```sh
flutter test   # needs ffmpeg on PATH for the encoder/server test
```
