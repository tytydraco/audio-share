// What Windows reports as playing, through Global System Media Transport
// Controls (Spotify, browsers, most players). A background thread polls every
// second, since WinRT's blocking calls can't run on the UI thread, and keeps
// the latest "title \x1f artist" for Dart to read.
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Media.Control.h>

#include <atomic>
#include <chrono>
#include <cstring>
#include <mutex>
#include <string>
#include <thread>

using namespace winrt::Windows::Media::Control;

namespace {

std::mutex g_lock;
std::string g_song;
std::atomic<bool> g_running{false};
std::thread g_thread;

std::string Current(GlobalSystemMediaTransportControlsSessionManager const& manager) {
  for (auto const& session : manager.GetSessions()) {
    auto status = session.GetPlaybackInfo().PlaybackStatus();
    if (status != GlobalSystemMediaTransportControlsSessionPlaybackStatus::Playing) continue;
    auto props = session.TryGetMediaPropertiesAsync().get();
    auto title = winrt::to_string(props.Title());
    if (title.empty()) continue;
    return title + '\x1f' + winrt::to_string(props.Artist());
  }
  return {};
}

void Poll() {
  winrt::init_apartment(winrt::apartment_type::multi_threaded);
  GlobalSystemMediaTransportControlsSessionManager manager{nullptr};
  while (g_running) {
    std::string song;
    try {
      if (!manager) manager = GlobalSystemMediaTransportControlsSessionManager::RequestAsync().get();
      song = Current(manager);
    } catch (...) {
      manager = nullptr;  // try again on the next round
    }
    {
      std::lock_guard<std::mutex> lock(g_lock);
      g_song = song;
    }
    for (int i = 0; i < 10 && g_running; i++) {
      std::this_thread::sleep_for(std::chrono::milliseconds(100));
    }
  }
  winrt::uninit_apartment();
}

}  // namespace

extern "C" {

__declspec(dllexport) void np_start() {
  if (g_running.exchange(true)) return;
  g_thread = std::thread(Poll);
}

__declspec(dllexport) void np_stop() {
  if (!g_running.exchange(false)) return;
  if (g_thread.joinable()) g_thread.join();
}

// Copies the latest "title\x1fartist" (UTF-8, empty when nothing plays) into
// out and returns its length, or the needed size when out is too small.
__declspec(dllexport) int np_get(char* out, int size) {
  std::lock_guard<std::mutex> lock(g_lock);
  int length = static_cast<int>(g_song.size());
  if (length < size) std::memcpy(out, g_song.c_str(), length + 1);
  return length;
}

}
