// macOS capture through a Core Audio process tap (macOS 14.2 and later).
//
// A global, unmuted stereo tap is wrapped in a private aggregate device, whose
// IO block copies the tapped audio into the ring buffer. The first start asks
// the user for audio-capture permission (NSAudioCaptureUsageDescription).
#import <AudioToolbox/AudioToolbox.h>
#import <CoreAudio/CATapDescription.h>
#import <CoreAudio/CoreAudio.h>
#import <Foundation/Foundation.h>

#include "ring_buffer.h"
#include "system_audio_capture.h"

enum { kChunkFrames = 512 };

static AudioObjectID g_tap = kAudioObjectUnknown;
static AudioObjectID g_aggregate = kAudioObjectUnknown;
static AudioDeviceIOProcID g_proc = NULL;
static dispatch_queue_t g_queue;
static sac_ring g_ring;
static int g_rate = 48000;
static int g_running = 0;
static char g_error[256] = "";

static int fail(const char* what, OSStatus status) {
  snprintf(g_error, sizeof g_error, "%s (OSStatus %d)", what, (int)status);
  sac_stop();
  return -1;
}

static OSStatus get_property(AudioObjectID object, AudioObjectPropertySelector selector,
                             UInt32 size, void* data) {
  AudioObjectPropertyAddress address = {selector, kAudioObjectPropertyScopeGlobal,
                                        kAudioObjectPropertyElementMain};
  return AudioObjectGetPropertyData(object, &address, 0, NULL, &size, data);
}

// Writes one AudioBuffer list to the ring as interleaved stereo.
static void write_buffers(const AudioBufferList* in) {
  if (in->mNumberBuffers == 0) return;
  const AudioBuffer* first = &in->mBuffers[0];
  if (in->mNumberBuffers == 1 && first->mNumberChannels == 2) {
    sac_ring_write(&g_ring, (const float*)first->mData, first->mDataByteSize / sizeof(float));
    return;
  }
  // Planar (one buffer per channel) or mono: interleave in small chunks.
  const float* left = (const float*)first->mData;
  const float* right = in->mNumberBuffers > 1 ? (const float*)in->mBuffers[1].mData : left;
  UInt32 step = first->mNumberChannels;  // 1 for planar buffers
  UInt32 frames = first->mDataByteSize / (sizeof(float) * step);
  float chunk[kChunkFrames * 2];
  for (UInt32 done = 0; done < frames;) {
    UInt32 n = MIN(kChunkFrames, frames - done);
    for (UInt32 i = 0; i < n; i++) {
      chunk[2 * i] = left[(done + i) * step];
      chunk[2 * i + 1] = right[(done + i) * step];
    }
    sac_ring_write(&g_ring, chunk, n * 2);
    done += n;
  }
}

int sac_start(void) {
  if (g_running) return 0;
  g_error[0] = '\0';
  if (@available(macOS 14.2, *)) {
    @autoreleasepool {
      CATapDescription* tap =
          [[CATapDescription alloc] initStereoGlobalTapButExcludeProcesses:@[]];
      tap.privateTap = YES;
      tap.muteBehavior = CATapUnmuted;
      OSStatus status = AudioHardwareCreateProcessTap(tap, &g_tap);
      if (status != noErr) return fail("Could not create the system audio tap", status);

      AudioStreamBasicDescription format;
      status = get_property(g_tap, kAudioTapPropertyFormat, sizeof format, &format);
      if (status != noErr) return fail("Could not read the tap format", status);
      if (!(format.mFormatFlags & kAudioFormatFlagIsFloat) || format.mBitsPerChannel != 32) {
        return fail("Unexpected tap sample format", kAudioHardwareUnsupportedOperationError);
      }
      g_rate = (int)format.mSampleRate;

      AudioDeviceID output;
      status = get_property(kAudioObjectSystemObject,
                            kAudioHardwarePropertyDefaultSystemOutputDevice, sizeof output,
                            &output);
      CFStringRef outputUID = NULL;
      if (status == noErr) {
        status = get_property(output, kAudioDevicePropertyDeviceUID, sizeof outputUID,
                              &outputUID);
      }
      if (status != noErr) return fail("Could not find the output device", status);
      NSString* outputID = CFBridgingRelease(outputUID);

      NSDictionary* aggregate = @{
        @kAudioAggregateDeviceNameKey : @"Audio Share",
        @kAudioAggregateDeviceUIDKey : [NSUUID UUID].UUIDString,
        @kAudioAggregateDeviceMainSubDeviceKey : outputID,
        @kAudioAggregateDeviceIsPrivateKey : @YES,
        @kAudioAggregateDeviceIsStackedKey : @NO,
        @kAudioAggregateDeviceTapAutoStartKey : @YES,
        @kAudioAggregateDeviceSubDeviceListKey : @[ @{@kAudioSubDeviceUIDKey : outputID} ],
        @kAudioAggregateDeviceTapListKey : @[ @{
          @kAudioSubTapDriftCompensationKey : @YES,
          @kAudioSubTapUIDKey : tap.UUID.UUIDString,
        } ],
      };
      status = AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)aggregate,
                                                  &g_aggregate);
      if (status != noErr) return fail("Could not create the capture device", status);

      if (sac_ring_init(&g_ring, (size_t)g_rate * 2 * 2) != 0) {
        return fail("Out of memory", kAudioHardwareUnspecifiedError);
      }
      g_queue = dispatch_queue_create("audio_share.capture", DISPATCH_QUEUE_SERIAL);
      status = AudioDeviceCreateIOProcIDWithBlock(
          &g_proc, g_aggregate, g_queue,
          ^(const AudioTimeStamp* now, const AudioBufferList* in, const AudioTimeStamp* inTime,
            AudioBufferList* out, const AudioTimeStamp* outTime) {
            write_buffers(in);
          });
      if (status == noErr) status = AudioDeviceStart(g_aggregate, g_proc);
      if (status != noErr) return fail("Could not start capturing", status);
      g_running = 1;
      return 0;
    }
  }
  snprintf(g_error, sizeof g_error, "Hosting needs macOS 14.2 or later");
  return -1;
}

void sac_stop(void) {
  if (g_aggregate != kAudioObjectUnknown) {
    if (g_proc) {
      AudioDeviceStop(g_aggregate, g_proc);
      AudioDeviceDestroyIOProcID(g_aggregate, g_proc);
      g_proc = NULL;
    }
    AudioHardwareDestroyAggregateDevice(g_aggregate);
    g_aggregate = kAudioObjectUnknown;
  }
  if (g_tap != kAudioObjectUnknown) {
    if (@available(macOS 14.2, *)) AudioHardwareDestroyProcessTap(g_tap);
    g_tap = kAudioObjectUnknown;
  }
  if (g_queue) {
    dispatch_sync(g_queue, ^{});  // let any in-flight IO block finish
    g_queue = nil;
  }
  sac_ring_free(&g_ring);
  g_running = 0;
}

int sac_sample_rate(void) { return g_rate; }
int sac_channels(void) { return 2; }

int sac_read(float* out, int max_frames) {
  if (!g_running) return 0;
  return (int)(sac_ring_read(&g_ring, out, (size_t)max_frames * 2) / 2);
}

const char* sac_last_error(void) { return g_error; }
