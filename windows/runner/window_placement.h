#ifndef RUNNER_WINDOW_PLACEMENT_H_
#define RUNNER_WINDOW_PLACEMENT_H_

#include <windows.h>

// Remembers the size, position and maximized state of the main window between
// launches, in the current user's registry (HKCU\Software\Clairemomix).

// Applies the saved placement to |window|, which must still be hidden. With
// nothing saved, or if the saved monitor is gone, centers the window on the
// current monitor, within 85 % of its work area.
// Returns true if the window should be shown maximized.
bool RestoreWindowPlacement(HWND window);

// Saves the current placement of |window|.
void SaveWindowPlacement(HWND window);

#endif  // RUNNER_WINDOW_PLACEMENT_H_
