# system_audio_capture

Small FFI plugin that captures what the computer is playing, as 32-bit float PCM.

| Platform | How |
|---|---|
| Linux | PulseAudio `@DEFAULT_MONITOR@` source via [miniaudio](https://miniaud.io) (works on PipeWire through pipewire-pulse) |
| Windows 10/11 | WASAPI loopback of the default output via miniaudio |
| macOS 14.2+ | Core Audio process tap on a private aggregate device |

```dart
final capture = SystemAudioCapture.start();
capture.pcm.listen((Float32List frames) { /* interleaved, capture.sampleRate Hz */ });
await capture.stop();
```
