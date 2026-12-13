"""Applies Turbo Share's Windows setup to the project made by `flutter create`:
single instance lock, window title/size, minimum window size, Runner.rc
names and the app icon. Missing patterns only print a warning."""
import pathlib
import re
import shutil
import sys

app = pathlib.Path(sys.argv[1]).resolve()
root = pathlib.Path(__file__).resolve().parent.parent
runner = app / "windows" / "runner"

def warn(msg):
    print("[warn]", msg)

# ---- main.cpp: single instance + title + default size
p = runner / "main.cpp"
s = p.read_text(encoding="utf-8")
single = r'''
  // Turbo Share: only one instance (prevents port conflicts).
  HANDLE ts_mutex = ::CreateMutexW(nullptr, TRUE, L"Local\\TurboShare.SingleInstance");
  if (ts_mutex != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"Turbo Share");
    if (existing != nullptr) {
      ::ShowWindow(existing, SW_RESTORE);
      ::SetForegroundWindow(existing);
    }
    return EXIT_SUCCESS;
  }
'''
m = re.search(r"wWinMain\s*\([^)]*\)\s*\{", s)
if m and "TurboShare.SingleInstance" not in s:
    s = s[: m.end()] + single + s[m.end():]
    print("[ok] single instance")
elif not m:
    warn("wWinMain not found")
s2 = re.sub(r'window\.Create\(L"[^"]*"', 'window.Create(L"Turbo Share"', s)
if s2 == s:
    warn("window title not changed")
s = s2
s2 = re.sub(r"Win32Window::Size size\(\s*\d+\s*,\s*\d+\s*\)", "Win32Window::Size size(1100, 760)", s)
if s2 == s:
    warn("window size not changed")
s = s2
p.write_text(s, encoding="utf-8")

# ---- flutter_window.cpp: minimum window size
p = runner / "flutter_window.cpp"
s = p.read_text(encoding="utf-8")
minsize = '''
    case WM_GETMINMAXINFO: {
      auto* info = reinterpret_cast<MINMAXINFO*>(lparam);
      const double scale = FlutterDesktopGetDpiForHWND(hwnd) / 96.0;
      info->ptMinTrackSize.x = static_cast<LONG>(420 * scale);
      info->ptMinTrackSize.y = static_cast<LONG>(640 * scale);
      return 0;
    }'''
idx = s.find("switch (message) {")
if idx >= 0 and "WM_GETMINMAXINFO" not in s:
    at = idx + len("switch (message) {")
    s = s[:at] + minsize + s[at:]
    p.write_text(s, encoding="utf-8")
    print("[ok] minimum window size")
else:
    warn("flutter_window.cpp switch not found")

# ---- Runner.rc: names
p = runner / "Runner.rc"
if p.exists():
    s = p.read_text(encoding="utf-8", errors="ignore")
    s = re.sub(r'(VALUE "(?:FileDescription|ProductName)",\s*)"[^"]*"', r'\1"Turbo Share"', s)
    p.write_text(s, encoding="utf-8")
    print("[ok] Runner.rc")

# ---- icon
ico = root / "platform" / "windows" / "app_icon.ico"
dst = runner / "resources" / "app_icon.ico"
if ico.exists():
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(ico, dst)
    print("[ok] app_icon.ico")
