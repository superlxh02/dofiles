"""Bridge kitty OS window creation and shell exit to the desktop animations."""
import os
import subprocess
import sys

_helper = os.path.expanduser("~/.config/aerospace/center-window")
_native_ids = {}


def on_resize(boss, window, data):
    if sys.platform != "darwin" or window.os_window_id in _native_ids:
        return
    if window.destroyed or window.os_window_id not in boss.os_window_map:
        return
    # Look up the native ID on the first live resize. On macOS an app quit
    # can destroy the underlying GLFW window before on_close is dispatched.
    try:
        from kitty.fast_data_types import cocoa_window_id
        wid = cocoa_window_id(window.os_window_id)
        if wid:
            _native_ids[window.os_window_id] = str(wid)
            subprocess.Popen(
                [_helper, "kitty-open", str(wid)],
                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
    except (ImportError, OSError):
        pass


def on_close(boss, window, data):
    if sys.platform != "darwin":
        return
    if any(w is not window and w.os_window_id == window.os_window_id
           for w in boss.window_id_map.values()):
        return
    wid = _native_ids.pop(window.os_window_id, None)
    if wid:
        try:
            # Keep the request out of kitty's own event loop during teardown.
            # A slow guard must not hold the terminal open.
            request = subprocess.Popen(
                [_helper, "kitty-close", wid],
                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
            request.wait(timeout=0.035)
        except (OSError, subprocess.TimeoutExpired):
            pass
