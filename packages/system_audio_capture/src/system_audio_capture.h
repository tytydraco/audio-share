// System (loopback) audio capture.
//
// One tiny C API shared by every desktop platform. Captured audio is
// interleaved 32-bit float PCM, kept in a ring buffer that Dart drains with
// sac_read() on a timer. When the system is silent some backends deliver no
// data at all; the Dart side fills those gaps with silence.
#ifndef SYSTEM_AUDIO_CAPTURE_H
#define SYSTEM_AUDIO_CAPTURE_H

#if _WIN32
#define SAC_EXPORT __declspec(dllexport)
#else
#define SAC_EXPORT __attribute__((visibility("default"))) __attribute__((used))
#endif

#ifdef __cplusplus
extern "C" {
#endif

// Starts capturing the default output device. Returns 0 on success.
SAC_EXPORT int sac_start(void);

// Stops capturing and releases the device. Safe to call when stopped.
SAC_EXPORT void sac_stop(void);

// Sample rate and channel count of the PCM returned by sac_read().
// Valid after a successful sac_start().
SAC_EXPORT int sac_sample_rate(void);
SAC_EXPORT int sac_channels(void);

// Copies up to max_frames frames into out. Returns the number of frames copied.
SAC_EXPORT int sac_read(float* out, int max_frames);

// A human-readable description of the last failure, or "" if none.
SAC_EXPORT const char* sac_last_error(void);

#ifdef __cplusplus
}
#endif

#endif
