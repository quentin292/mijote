#include "window_placement.h"

#include <algorithm>

namespace {

constexpr const wchar_t kRegistryKey[] = L"Software\\Clairemomix";
constexpr const wchar_t kRegistryValue[] = L"WindowPlacement";

// Smaller saved sizes are considered corrupt.
constexpr LONG kMinimumExtent = 200;

struct SavedPlacement {
  RECT normal;
  DWORD maximized;
};

bool ReadPlacement(SavedPlacement* saved) {
  DWORD size = sizeof(*saved);
  LSTATUS result =
      RegGetValue(HKEY_CURRENT_USER, kRegistryKey, kRegistryValue,
                  RRF_RT_REG_BINARY, nullptr, saved, &size);
  return result == ERROR_SUCCESS && size == sizeof(*saved) &&
         saved->normal.right - saved->normal.left >= kMinimumExtent &&
         saved->normal.bottom - saved->normal.top >= kMinimumExtent;
}

// Centers a |width| x |height| window on the monitor it is currently on.
void CenterWindow(HWND window, LONG width, LONG height) {
  MONITORINFO info = {};
  info.cbSize = sizeof(info);
  if (!GetMonitorInfo(MonitorFromWindow(window, MONITOR_DEFAULTTOPRIMARY),
                      &info)) {
    return;
  }
  const LONG area_width = info.rcWork.right - info.rcWork.left;
  const LONG area_height = info.rcWork.bottom - info.rcWork.top;
  width = std::min(width, area_width * 85 / 100);
  height = std::min(height, area_height * 85 / 100);
  SetWindowPos(window, nullptr, info.rcWork.left + (area_width - width) / 2,
               info.rcWork.top + (area_height - height) / 2, width, height,
               SWP_NOZORDER | SWP_NOACTIVATE);
}

}  // namespace

bool RestoreWindowPlacement(HWND window) {
  SavedPlacement saved = {};
  if (!ReadPlacement(&saved)) {
    RECT current;
    if (GetWindowRect(window, &current)) {
      CenterWindow(window, current.right - current.left,
                   current.bottom - current.top);
    }
    return false;
  }

  if (MonitorFromRect(&saved.normal, MONITOR_DEFAULTTONULL) == nullptr) {
    CenterWindow(window, saved.normal.right - saved.normal.left,
                 saved.normal.bottom - saved.normal.top);
    return saved.maximized != 0;
  }

  WINDOWPLACEMENT placement = {};
  placement.length = sizeof(placement);
  placement.showCmd = SW_HIDE;
  placement.rcNormalPosition = saved.normal;
  // Moving to a monitor with another scale factor makes Windows resize the
  // window; the second call, made from that monitor, sets the exact size.
  SetWindowPlacement(window, &placement);
  SetWindowPlacement(window, &placement);
  return saved.maximized != 0;
}

void SaveWindowPlacement(HWND window) {
  WINDOWPLACEMENT placement = {};
  placement.length = sizeof(placement);
  if (!GetWindowPlacement(window, &placement)) {
    return;
  }
  SavedPlacement saved = {};
  saved.normal = placement.rcNormalPosition;
  saved.maximized =
      placement.showCmd == SW_SHOWMAXIMIZED ||
      (placement.showCmd == SW_SHOWMINIMIZED &&
       (placement.flags & WPF_RESTORETOMAXIMIZED) != 0);
  RegSetKeyValue(HKEY_CURRENT_USER, kRegistryKey, kRegistryValue, REG_BINARY,
                 &saved, sizeof(saved));
}
