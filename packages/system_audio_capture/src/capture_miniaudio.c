// Windows and Linux capture, built on miniaudio.
//
// Windows: WASAPI loopback of the default render device.
// Linux:   the PulseAudio "@DEFAULT_MONITOR@" source, which also works on
//          PipeWire through pipewire-pulse.
#include "system_audio_capture.h"

#define MINIAUDIO_IMPLEMENTATION
#define MA_NO_DECODING
#define MA_NO_ENCODING
#define MA_NO_GENERATION
#define MA_NO_RESOURCE_MANAGER
#define MA_NO_NODE_GRAPH
#define MA_NO_ENGINE
#if defined(_WIN32)
#define MA_ENABLE_ONLY_SPECIFIC_BACKENDS
#define MA_ENABLE_WASAPI
#elif defined(__linux__)
#define MA_ENABLE_ONLY_SPECIFIC_BACKENDS
#define MA_ENABLE_PULSEAUDIO
#endif
#include "third_party/miniaudio.h"

#define SAC_RATE 48000
#define SAC_CHANNELS 2

static ma_context g_context;
static ma_device g_device;
static int g_running = 0;
static ma_pcm_rb g_ring;  // lock-free single-producer, single-consumer
static char g_error[256] = "";

static void on_data(ma_device* device, void* output, const void* input,
                    ma_uint32 frames) {
  (void)device;
  (void)output;
  const float* src = (const float*)input;
  // Two passes cover the wrap-around; whatever doesn't fit is dropped.
  for (int pass = 0; pass < 2 && frames > 0; pass++) {
    ma_uint32 n = frames;
    void* dst;
    if (ma_pcm_rb_acquire_write(&g_ring, &n, &dst) != MA_SUCCESS || n == 0) break;
    if (src) {
      memcpy(dst, src, n * SAC_CHANNELS * sizeof(float));
      src += n * SAC_CHANNELS;
    } else {
      memset(dst, 0, n * SAC_CHANNELS * sizeof(float));
    }
    ma_pcm_rb_commit_write(&g_ring, n);
    frames -= n;
  }
}

static int fail(const char* what, ma_result result) {
  snprintf(g_error, sizeof g_error, "%s: %s", what, ma_result_description(result));
  return -1;
}

int sac_start(void) {
  if (g_running) return 0;
  g_error[0] = '\0';

  ma_result result = ma_context_init(NULL, 0, NULL, &g_context);
  if (result != MA_SUCCESS) return fail("Audio backend unavailable", result);

#if defined(_WIN32)
  ma_device_config config = ma_device_config_init(ma_device_type_loopback);
#else
  ma_device_config config = ma_device_config_init(ma_device_type_capture);
  ma_device_id monitor;
  memset(&monitor, 0, sizeof monitor);
  strcpy(monitor.pulse, "@DEFAULT_MONITOR@");
  config.capture.pDeviceID = &monitor;
#endif
  config.capture.format = ma_format_f32;
  config.capture.channels = SAC_CHANNELS;
  config.sampleRate = SAC_RATE;
  config.dataCallback = on_data;

  result = ma_pcm_rb_init(ma_format_f32, SAC_CHANNELS, SAC_RATE * 2, NULL, NULL, &g_ring);
  if (result != MA_SUCCESS) {
    ma_context_uninit(&g_context);
    return fail("Out of memory", result);
  }
  result = ma_device_init(&g_context, &config, &g_device);
  if (result == MA_SUCCESS) result = ma_device_start(&g_device);
  if (result != MA_SUCCESS) {
    ma_device_uninit(&g_device);
    ma_context_uninit(&g_context);
    ma_pcm_rb_uninit(&g_ring);
    return fail("Could not open system audio", result);
  }
  g_running = 1;
  return 0;
}

void sac_stop(void) {
  if (!g_running) return;
  ma_device_uninit(&g_device);
  ma_context_uninit(&g_context);
  ma_pcm_rb_uninit(&g_ring);
  g_running = 0;
}

int sac_sample_rate(void) { return SAC_RATE; }
int sac_channels(void) { return SAC_CHANNELS; }

int sac_read(float* out, int max_frames) {
  if (!g_running) return 0;
  int total = 0;
  for (int pass = 0; pass < 2 && total < max_frames; pass++) {
    ma_uint32 n = (ma_uint32)(max_frames - total);
    void* src;
    if (ma_pcm_rb_acquire_read(&g_ring, &n, &src) != MA_SUCCESS || n == 0) break;
    memcpy(out + total * SAC_CHANNELS, src, n * SAC_CHANNELS * sizeof(float));
    ma_pcm_rb_commit_read(&g_ring, n);
    total += (int)n;
  }
  return total;
}

const char* sac_last_error(void) { return g_error; }
