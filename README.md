# Audio Share

Broadcast everything your computer is playing to listeners on any device, like
a one-way walkie-talkie. One desktop hosts; phones, tablets, browsers and other
computers listen.

- **Host** (Linux, Windows, macOS 14.2+): captures system audio and streams it
  as Ogg Opus 192 kbps (`live`) and MP3 320 kbps (`live.mp3`).
- **Listen** (Android, iOS, Linux, Windows, macOS, web): enter the address the
  host shows and press Listen. Every app listener holds the same 1.5 s buffer, so devices
  stay within a fraction of a second of each other.
- **No app?** Open the relay in any browser (`http://ssh.tytydraco.xyz:8080/`),
  or play its `live.mp3` in VLC.

## Relay or direct

- **Relay (default):** the host pushes its stream to a relay server, such as
  `ssh.tytydraco.xyz:8080`, which carries one broadcast at a time. Hosts and
  listeners only make outgoing connections, so nobody forwards a port;
  listeners type the relay's address. Run your own relay with [relay/](relay/).
- **Direct:** the host serves listeners itself on a port (default 8000).
  Good on the same Wi-Fi; over the internet the host must forward that port.

## How it works

```
system audio ─► capture (native) ─► ffmpeg_kit ─► HTTP server ─► listeners
                float PCM, 48 kHz   Opus + MP3     one port       media_kit
```

| Part | Code |
|---|---|
| Capture | `packages/system_audio_capture`: miniaudio (PulseAudio/PipeWire monitor on Linux, WASAPI loopback on Windows), Core Audio process tap on macOS |
| Encode | `lib/host/encoder.dart`: one ffmpeg run, PCM in and both streams out over loopback TCP |
| Serve | `packages/audio_stream`: a `Room` that fans a broadcast out to listeners, who join at the live edge; listeners more than about 6 s behind are dropped. Used directly by the host (`lib/host/stream_server.dart`) and by the relay (`relay/`) |
| Relay upload | `RelayPublisher` in `packages/audio_stream`: two long HTTP uploads that reconnect on their own |
| Listen | `lib/listen/sync_player.dart`: media_kit with buffer-based speed correction and auto-reconnect |

There is no authentication: anyone who knows the address can listen. The
host sees each listener's IP address, device and browser (from its
User-Agent), stream format and when they joined; the same list is at
`/status` on the relay or host.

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
  the built app from Finder (or `open "build/macos/Build/Products/Debug/Audio Share.app"`)
  and click Allow, or add the IDE/terminal under System Settings > Privacy &
  Security > Screen & System Audio Recording > System Audio Recording Only.
- **Web:** streams are plain HTTP, so load the web app over `http://` too;
  browsers block an `http://` stream on an `https://` page. Safari can't play
  Ogg Opus; send Safari users the relay's page, which plays MP3.

Every push builds all platforms in GitHub Actions; download the builds from
the run's artifacts.

## Tests

```sh
flutter test                                  # app; needs ffmpeg on PATH
(cd packages/audio_stream && dart test)
(cd relay && dart test)                       # relay end to end; needs ffmpeg
```
