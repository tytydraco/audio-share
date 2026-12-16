# Radio Host & Radio Client

Broadcast everything your computer is playing to listeners on any device, like
a one-way walkie-talkie. Two apps, with the same icon:

- **Radio Host** (`apps/host`; Linux, Windows, macOS 14.2+): captures system
  audio and streams it as Ogg Opus 192 kbps (`live`) and MP3 320 kbps
  (`live.mp3`).
- **Radio Client** (`apps/client`; Android, iOS, Linux, Windows, macOS, web): a
  small listener. Enter the address the host shows and press Listen. Every
  listener holds the same short buffer (about 0.75 s), so devices stay within
  a fraction of a second of each other. It keeps playing with the screen off
  on phones and in mobile browsers, with lock-screen controls.
- **No app?** Open the relay in any browser (`http://ssh.tytydraco.xyz:8080/`),
  or play its `live.mp3` in VLC. The page shows whether anyone is live.

## Relay or direct

- **Relay (default):** the host pushes its stream to a relay server, such as
  `ssh.tytydraco.xyz:8080`, which carries one broadcast at a time. Hosts and
  listeners only make outgoing connections, so nobody forwards a port;
  listeners type the relay's address. Run your own relay with [relay/](relay/).
- **Direct:** the host serves listeners itself on a port (default 8000).
  Good on the same Wi-Fi; over the internet the host must forward that port.

## How it works

```
system audio ─► capture (native) ─► ffmpeg_kit ─► HTTP server ─► Radio Client
                float PCM, 48 kHz   Opus + MP3     or relay       or a browser
```

| Part | Code |
|---|---|
| Capture | `packages/system_audio_capture`: miniaudio (PulseAudio/PipeWire monitor on Linux, WASAPI loopback on Windows), Core Audio process tap on macOS |
| Encode | `apps/host/lib/encoder.dart`: one ffmpeg run, PCM in and both streams out over loopback TCP |
| Serve | `packages/audio_stream`: a `Room` that fans a broadcast out to listeners, who join at the live edge; listeners more than about 6 s behind are dropped. Used directly by the host (`apps/host/lib/stream_server.dart`) and by the relay (`relay/`) |
| Relay upload | `RelayPublisher` in `packages/audio_stream`: two long HTTP uploads that reconnect on their own |
| Listen | `apps/client/lib/sync_player.dart`: buffer-based speed correction and auto-reconnect. Plays through media_kit on native platforms and a plain `<audio>` element on the web (`apps/client/lib/platform/`); audio_service keeps phones playing in the background |

## Now playing

Listeners see the song the host is playing, on the page, in Radio Client and
on their lock screens. Radio Host reads it from the computer's media
controls, so it works with Spotify, Apple Music, YouTube in a browser, VLC
and most other players (`packages/now_playing`):

- **Linux:** MPRIS over D-Bus.
- **Windows:** the system media controls (Global System Media Transport
  Controls).
- **macOS:** Apple keeps Now Playing private since macOS 15.4, so Radio Host
  runs the vendored [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter)
  through the system's `/usr/bin/perl`, which may still read it. That needs
  the app sandbox off. If a macOS update breaks it, songs just stop showing.

The host can also type a title, which overrides what the player reports.

There is no authentication: anyone who knows the address can listen. The
host sees each listener's IP address, device and browser (from its
User-Agent), stream format and when they joined; the same list is at
`/status` on the relay or host.

## Building

Install [Flutter](https://docs.flutter.dev/get-started/install) (stable), then
build either app from its folder:

```sh
cd apps/host   && flutter run -d linux     # or windows, macos
cd apps/client && flutter run -d android   # or ios, linux, windows, macos, chrome
```

Platform notes:

- **Linux** needs `clang cmake ninja-build pkg-config libgtk-3-dev
  libjson-glib-dev` to build, plus `libmpv-dev` for Radio Client. Radio Host
  needs PulseAudio or PipeWire (with pipewire-pulse) and x86_64.
- **Windows** needs Visual Studio 2022 with "Desktop development with C++".
  Radio Host is x86_64 only.
- **macOS:** Radio Host asks for audio-capture permission the first time you
  start a broadcast, and needs macOS 14.2 or later; Radio Client works on 12+.
  macOS charges that permission to the app that *launched* Radio Host: run
  from an IDE or terminal (`flutter run`), it is the IDE or terminal, which
  gets no prompt and is silently denied, so listeners hear only silence. Open
  the built app from Finder (or `open "apps/host/build/macos/Build/Products/Debug/Radio Host.app"`)
  and click Allow, or add the IDE/terminal under System Settings > Privacy &
  Security > Screen & System Audio Recording > System Audio Recording Only.
- **Web:** build with `flutter build web --no-web-resources-cdn` and serve
  `build/web` over `http://`; browsers block an `http://` stream on an
  `https://` page. The web client and the relay page play Opus, or MP3 where
  the browser lacks Opus (older Safari).

App icons come from `assets/icon`; after changing them, run
`dart run icons_launcher:create` in each app folder.

Every push builds both apps for all their platforms in GitHub Actions;
download the builds from the run's artifacts.

## Tests

```sh
(cd apps/host && flutter test)                # needs ffmpeg on PATH
(cd packages/audio_stream && dart test)
(cd relay && dart test)                       # relay end to end; needs ffmpeg
```
